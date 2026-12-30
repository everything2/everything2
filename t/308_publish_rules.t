#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 308_publish_rules.t
#
# The rules for publishing a draft, through /api/drafts:
#   - an empty draft, or a second writeup by the same author in an e2node, is
#     refused (#4940);
#   - a maintenance e2node earns nothing and stays out of New Writeups (#4941);
#   - publishing as another account: nobody gets the XP, and a new e2node is
#     made by that account (#4940);
#   - a draft that was a writeup before keeps its C! count, and starts out
#     hidden from New Writeups (#4942, #4940);
#   - a draft can be attached to an e2node, whose page lists it for whoever may
#     read it, until it's published (#4946).
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use TestSeed;
use TestRoute;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => "app.psgi unavailable";
my $APP   = $Everything::APP;
my $root  = $DB->getNode('root', 'user');

my $editor  = $DB->getNode('genericeditor', 'user');
my $thing   = $DB->getNode('thing', 'writeuptype');
my %status  = map { my $n = $DB->getNode($_, 'publication_status'); ($_ => $n ? $n->{node_id} : 0) }
    qw(private public findable shared review removed);
my $writer  = TestSeed::make_user($DB, $APP, label => 'pub-w', experience => 100, password => 'blah');
my $reader  = TestSeed::make_user($DB, $APP, label => 'pub-r', experience => 100, password => 'blah');
ok($writer && $reader && $APP->get_blessed_node($editor)->is_editor, 'a writer, a reader and an editor');

my $stamp = "Publish rules $$ " . time();
my (@e2nodes, @drafts);
END {
    if ($DB) {
        for my $id (@drafts) {
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 1, 1) if $n;
            $DB->sqlDelete($_->[0], "$_->[1]=$id")
                for ['draft', 'draft_id'], ['writeup', 'writeup_id'], ['newwriteup', 'node_id'], ['vote', 'vote_id'],
                    ['coolwriteups', 'coolwriteups_id'], ['nodenote', 'nodenote_nodeid'], ['links', 'from_node'];
        }
        for my $id (@e2nodes) {
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->sqlDelete('links', "to_node=$id OR from_node=$id");
            $DB->sqlDelete('nodenote', "nodenote_nodeid=$id");
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my $n = 0;
my $new_e2node = sub {
    my $id = $DB->insertNode("$stamp " . ++$n, 'e2node', $root, {}, 1);
    push @e2nodes, $id;
    return $id;
};
my $new_draft = sub {
    my ($author, $text, $status, %extra) = @_;
    my $r = $route->post($author, '/api/drafts', { title => "$stamp draft " . ++$n, doctext => $text, %extra });
    my $id = $r->{draft}{node_id} or BAIL_OUT("couldn't create a draft: " . encode_json($r));
    push @drafts, $id;
    if ($status) {
        my $draft = $DB->getNodeById($id, 'force');
        $draft->{publication_status} = $status{$status};
        $DB->updateNode($draft, -1);
    }
    return $id;
};
my $publish = sub {
    my ($author, $draft, $e2node, %extra) = @_;
    return $route->post($author, "/api/drafts/$draft/publish",
        { parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id}, %extra });
};
my $type = sub { my ($id) = @_; return $DB->getNodeById($id, 'force')->{type}{title} };
my $xp   = sub { my ($u) = @_; return int $DB->sqlSelect('experience', 'user', "user_id=$u->{node_id}") };

subtest 'an empty draft is not published' => sub {
    my $e2node = $new_e2node->();
    for my $case (['no text', ''], ['only spaces', " \n&nbsp; "], ['only tags', '<p><br></p><!-- nothing here -->']) {
        my ($name, $text) = @$case;
        my $draft = $new_draft->($writer, $text);
        my $r = $publish->($writer, $draft, $e2node);
        is($route->status, 200, "$name: HTTP 200");
        is($r->{success}, 0, '... refused');
        is($r->{error}, 'empty_draft', '... as an empty draft');
        ok($r->{message}, '... with a message to show');
        is($type->($draft), 'draft', '... and it is still a draft');
    }
};

subtest 'one writeup per author in an e2node' => sub {
    my $e2node = $new_e2node->();
    my $first  = $new_draft->($writer, 'My first take on this.');
    my $r = $publish->($writer, $first, $e2node);
    ok($r->{success}, 'the first is published') or diag explain $r;

    my $second = $new_draft->($writer, 'My second take on this.');
    my $before = $xp->($writer);
    $r = $publish->($writer, $second, $e2node);
    is($route->status, 200, 'the second: HTTP 200');
    is($r->{success}, 0, '... refused');
    is($r->{error}, 'already_have_writeup', '... because there is one already');
    is($r->{writeup_id}, $first, '... and says which');
    is($type->($second), 'draft', '... it is still a draft');
    is($xp->($writer), $before, '... and earned nothing');

    my $other = $new_draft->($reader, 'Someone else has a take too.');
    ok($publish->($reader, $other, $e2node)->{success}, 'another member can still publish there');
    ok($publish->($writer, $second, $new_e2node->())->{success}, 'and the second can go in another e2node');
};

subtest 'maintenance e2nodes' => sub {
    my $ordinary = $new_e2node->();
    my $upkeep   = $new_e2node->();
    push @{ $Everything::CONF->maintenance_nodes }, $upkeep;

    my $before = $xp->($writer);
    my $wu = $new_draft->($writer, 'Please nuke this node.');
    ok($publish->($writer, $wu, $upkeep)->{success}, 'a member publishes in one');
    is($xp->($writer), $before, '... for no XP');
    is(int($DB->sqlSelect('notnew', 'writeup', "writeup_id=$wu")), 1, '... kept out of New Writeups, unasked');
    is($route->page($writer, $upkeep)->{e2node}{maintenance}, 1, '... and its page says it is one');

    $wu = $new_draft->($writer, 'An ordinary writeup.');
    ok($publish->($writer, $wu, $ordinary)->{success}, 'the same in an ordinary e2node');
    is($xp->($writer), $before + 5, '... earns 5 XP');
    is(int($DB->sqlSelect('notnew', 'writeup', "writeup_id=$wu")), 0, '... and is new');
    ok(!$route->page($writer, $ordinary)->{e2node}{maintenance}, '... whose page does not');
    pop @{ $Everything::CONF->maintenance_nodes };
};

subtest 'publishing as another account' => sub {
    my $as = $DB->getNode('everyone', 'user');
    plan skip_all => 'no "everyone" account' unless $as;
    my $ceder = TestSeed::make_user($DB, $APP, label => 'pub-a', experience => 5000, numwriteups => 50, password => 'blah');
    my $title = "$stamp anonymous";
    my $draft = $new_draft->($ceder, 'Nobody wrote this.');
    my ($mine, $theirs) = ($xp->($ceder), $xp->($as));

    my $r = $route->post($reader, "/api/drafts/$draft/parent", { e2node_title => $title, publish_as => 'everyone' });
    ok(!$r->{success}, "someone else's draft can't be given an e2node");

    my $own = $new_draft->($reader, 'Mine.');
    $r = $route->post($reader, "/api/drafts/$own/parent", { e2node_title => $title, publish_as => 'root' });
    is($route->status, 200, 'an account the member may not publish as: HTTP 200');
    is($r->{error}, 'cannot_publish_as', '... refused');
    ok(!$DB->getNode($title, 'e2node'), '... and no e2node is made');

    $r = $route->post($ceder, "/api/drafts/$draft/parent", { e2node_title => $title, publish_as => 'everyone' });
    ok($r->{success}, 'an e2node is made for the writeup') or diag explain $r;
    my $e2node = $DB->getNode($title, 'e2node') or return;
    push @e2nodes, $e2node->{node_id};
    is($DB->sqlSelect('createdby_user', 'e2node', "e2node_id=$e2node->{node_id}"), $as->{node_id},
        "... created by the account it's published as");

    ok($publish->($ceder, $draft, $e2node->{node_id}, publish_as => 'everyone')->{success}, 'published as "everyone"');
    is($DB->getNodeById($draft, 'force')->{author_user}, $as->{node_id}, '... who is the author');
    is($xp->($ceder), $mine, '... the real publisher earns nothing');
    is($xp->($as), $theirs, '... and neither does the account');
};

subtest 'a draft that was a writeup before' => sub {
    my $draft = $new_draft->($writer, 'This was here once already.');
    my $fresh = $new_draft->($writer, 'This never was.');
    my $hide  = sub { my ($who, $q) = @_; return $route->get($who, "/api/writeuptypes$q")->{hide_by_default} };

    is($hide->($writer, "?draft_id=$draft"), 0, 'a new draft starts with "hide" unticked');
    $DB->sqlInsert('vote', { voter_user => $reader->{node_id}, vote_id => $draft, weight => 1 });
    $DB->sqlInsert('coolwriteups', { cooledby_user => $_->{node_id}, coolwriteups_id => $draft }) for $reader, $editor;
    is($hide->($writer, "?draft_id=$draft"), 1, '... one with votes starts ticked');
    is($hide->($writer, "?draft_id=$fresh"), 0, '... which says nothing about the others');
    is($hide->($reader, "?draft_id=$draft"), 0, "... and isn't told to anyone but its author");

    ok($publish->($writer, $draft, $new_e2node->())->{success}, 'it is published again');
    is(int($DB->sqlSelect('cooled', 'writeup', "writeup_id=$draft")), 2, '... with the two C!s it had');

    my $vars = Everything::Settings->of($DB->getNodeById($writer->{node_id}, 'force'));
    $vars->{HideNewWriteups} = 1;
    Everything::Settings->save($DB->getNodeById($writer->{node_id}, 'force'), $vars);
    is($hide->($writer, ''), 1, 'the "Hide your new writeups by default" setting ticks it for everything');
};

subtest 'an editor republishing a removed writeup keeps its C!s' => sub {
    my $e2node = $new_e2node->();
    my $draft  = $new_draft->($writer, 'Removed by mistake.', 'removed');
    $DB->sqlInsert('coolwriteups', { cooledby_user => $reader->{node_id}, coolwriteups_id => $draft });
    my $r = $route->post($editor, "/api/drafts/$draft/republish",
        { e2node_id => $e2node, e2node_title => "$stamp $n", wrtype_writeuptype => $thing->{node_id} });
    ok($r->{success}, 'republished') or diag explain $r;
    is(int($DB->sqlSelect('cooled', 'writeup', "writeup_id=$draft")), 1, '... with its C!');
};

subtest 'drafts attached to an e2node' => sub {
    my $e2node = $new_e2node->();
    my %draft  = map { $_ => $new_draft->($writer, "A $_ draft.", $_, parent_e2node => $e2node) }
        qw(private public findable removed);
    my $listed = sub {
        my ($who) = @_;
        my %ids = map { $_->{node_id} => $_ } @{ $route->page($who, $e2node)->{attached_drafts} || [] };
        return { map { $_ => $ids{ $draft{$_} } ? 1 : 0 } keys %draft };
    };

    is_deeply($listed->($reader), { private => 0, public => 1, findable => 1, removed => 0 },
        'a member sees the public and findable ones');
    is_deeply($listed->(undef), { private => 0, public => 0, findable => 0, removed => 0 }, 'a guest sees none');
    is_deeply($listed->($editor), { private => 0, public => 1, findable => 1, removed => 1 },
        'an editor sees the removed one as well, but not the private one');
    is_deeply($listed->($writer), { private => 1, public => 1, findable => 1, removed => 1 }, 'the author sees all of them');

    my ($row) = grep { $_->{node_id} == $draft{public} } @{ $route->page($reader, $e2node)->{attached_drafts} };
    is($row->{author}{title}, $writer->{title}, 'each comes with its author');
    is($row->{status}, 'public', '... and status');
    ok(!exists $row->{doctext}, '... but not its text');

    ok($publish->($writer, $draft{public}, $e2node)->{success}, 'one is published');
    is($listed->($reader)->{public}, 0, '... and is no longer listed as a draft');

    my $moved = $new_e2node->();
    ok($route->post($writer, "/api/drafts/$draft{findable}/parent", { e2node_id => $moved })->{success}, 'another is moved');
    is($listed->($reader)->{findable}, 0, '... off this e2node');
    is(scalar(@{ $route->page($reader, $moved)->{attached_drafts} || [] }), 1, '... and onto the other');
};

done_testing();
