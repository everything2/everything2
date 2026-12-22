#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 311_blanked_writeups.t
#
# Saving a published writeup with no text left moves it to its author's drafts
# with the text it had, and cutting one to a few words tells the editors who
# follow "a writeup is blanked" (#4939). Through POST
# /api/writeups/:id/action/update.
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

my $editor = $DB->getNode('genericeditor', 'user');
my $thing  = $DB->getNode('thing', 'writeuptype');
my $notify = $DB->getNode('blankedwriteup', 'notification');
plan skip_all => 'missing seed nodes' unless $editor && $thing && $notify;
my $writer = TestSeed::make_user($DB, $APP, label => 'blank-w', experience => 100, password => 'blah');
my $other  = TestSeed::make_user($DB, $APP, label => 'blank-o', experience => 100, password => 'blah');

my $stamp = "Blanked $$ " . time();
my $text  = '<p>A writeup with a good few words in it.</p>';
my (@e2nodes, @writeups);
my $first_notified = int($DB->sqlSelect('MAX(notified_id)', 'notified') || 0);
END {
    if ($DB) {
        for my $id (@writeups) {
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 1, 1) if $n;
            $DB->sqlDelete($_->[0], "$_->[1]=$id")
                for ['draft', 'draft_id'], ['writeup', 'writeup_id'], ['newwriteup', 'node_id'], ['nodenote', 'nodenote_nodeid'];
            $DB->sqlDelete('notified', "notified_id > $first_notified AND args LIKE '%$id%'");
        }
        for my $id (@e2nodes) {
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->sqlDelete('nodenote', "nodenote_nodeid=$id");
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my $n = 0;
my $plant = sub {
    my $e2node = $DB->insertNode("$stamp " . ++$n, 'e2node', $root, {}, 1);
    push @e2nodes, $e2node;
    my $r = $route->post($writer, '/api/drafts', { title => "$stamp $n", doctext => $text });
    my $id = $r->{draft}{node_id};
    push @writeups, $id;
    $r = $route->post($writer, "/api/drafts/$id/publish", { parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id} });
    ok($r->{success}, 'a published writeup') or diag explain $r;
    return ($id, $e2node);
};
my $save = sub { my ($who, $id, $doctext) = @_; return $route->post($who, "/api/writeups/$id/action/update", { doctext => $doctext }) };
my $kind = sub { my ($id) = @_; return $DB->getNodeById($id, 'force')->{type}{title} };
my $kept = sub { my ($id) = @_; return $DB->sqlSelect('doctext', 'document', "document_id=$id") };
my $told = sub {
    my ($id) = @_;
    return int $DB->sqlSelect('COUNT(*)', 'notified',
        "notified_id > $first_notified AND notification_id=$notify->{node_id} AND args LIKE '%$id%'");
};

subtest 'saved with nothing in it' => sub {
    for my $blank ('', "<p>  </p>\n<p>&nbsp;</p>") {
        my ($id, $e2node) = $plant->();
        my $r = $save->($writer, $id, $blank);
        is($route->status, 200, 'HTTP 200');
        is($r->{success}, 1, '... accepted');
        is($r->{unpublished}, 1, '... and says the writeup was taken down');
        is($kind->($id), 'draft', '... it is a draft');
        is($kept->($id), $text, '... with the text it had');
        ok(!grep({ $_->{node_id} == $id } @{ $route->page($writer, $e2node)->{e2node}{group} || [] }), '... gone from the e2node');
    }
};

subtest 'cut to a few words' => sub {
    my ($id, $e2node) = $plant->();
    my $r = $save->($writer, $id, '<p>Never mind.</p>');
    ok($r->{node_id}, 'saved') or diag explain $r;
    is($kind->($id), 'writeup', '... it is still a writeup');
    is($kept->($id), '<p>Never mind.</p>', '... with the new text');
    is($told->($id), 1, '... and the editors are told');
    $save->($writer, $id, '<p>Nope.</p>');
    is($told->($id), 1, 'once, however short it gets after that');

    my $args = decode_json($DB->sqlSelect('args', 'notified', "notified_id > $first_notified AND args LIKE '%$id%' ORDER BY notified_id DESC LIMIT 1"));
    my $line = $APP->{db} ? Everything::Delegation::notification::blankedwriteup($DB, $APP, $args) : '';
    like($line, qr/\Q$stamp\E/, 'the notification names it');
    like($line, qr/\Q$writer->{title}\E/, '... and its author');
    is(Everything::Delegation::notification::blankedwriteup_is_valid($DB, $APP, $args), 1, '... and stands while it is short');
    $save->($writer, $id, $text);
    is(Everything::Delegation::notification::blankedwriteup_is_valid($DB, $APP, $args), 0, '... but not once the text is back');
};

subtest 'an ordinary edit' => sub {
    my ($id) = $plant->();
    ok($save->($writer, $id, "$text<p>And a few more.</p>")->{node_id}, 'saved');
    is($kind->($id), 'writeup', '... still a writeup');
    is($told->($id), 0, '... and nobody is told');
};

subtest "someone else's writeup" => sub {
    my ($id) = $plant->();
    $save->($other, $id, '');
    is($kind->($id), 'writeup', "a member can't blank it");
    is($kept->($id), $text, '... or change it');

    my $insured = $DB->getNode('insured', 'publication_status');
    $DB->sqlUpdate('draft', { publication_status => $insured->{node_id} }, "draft_id=$id");
    my $r = $save->($editor, $id, '');
    is($route->status, 200, 'an editor blanking an insured one: HTTP 200');
    is($r->{error}, 'writeup_insured', '... refused');
    is($kind->($id), 'writeup', '... and it stays');

    $DB->sqlUpdate('draft', { publication_status => 0 }, "draft_id=$id");
    is($save->($editor, $id, '')->{unpublished}, 1, 'once uninsured, an editor can');
    is($kind->($id), 'draft', '... sending it to its author');
};

done_testing();
