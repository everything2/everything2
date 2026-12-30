#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 301_editor_cool.t
#
# An editor cool (POST /api/cool/edcool/:id, through app.psgi) puts the node on
# Page of Cool, credits the editor in Editor Endorsements and "cooled by", and
# Cool Man Eddie tells the e2node's writeup authors (unless they've turned cool
# notifications off). Only the editor who cooled a node can uncool it, unless
# it's a nodeshell or they're no longer an editor; uncooling takes it off Page
# of Cool. Members who aren't editors can't cool.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $APP = $Everything::APP;

my $cooler  = $DB->getNode('genericeditor', 'user');
my $other   = $DB->getNode('e2e_editor', 'user');
my $writer  = TestSeed::make_user($DB, $APP, label => 'ec-w');
my $quiet   = TestSeed::make_user($DB, $APP, label => 'ec-q');
my $member  = TestSeed::make_user($DB, $APP, label => 'ec-m');
ok($APP->get_blessed_node($cooler)->is_editor && $APP->get_blessed_node($other)->is_editor && !$APP->get_blessed_node($member)->is_editor, 'two editors and a member');
{
    my $vars = Everything::Settings->of($quiet);
    $vars->{no_coolnotification} = 1;
    Everything::Settings->save($quiet, $vars);
    $DB->updateNode($quiet, -1);
}

my $coolnodes = $DB->getNode('coolnodes', 'nodegroup');
my $coollink  = $DB->getNode('coollink', 'linktype');
my $eddie     = $DB->getNode('Cool Man Eddie', 'user');
my $thing     = $DB->getNode('thing', 'writeuptype');
my $stamp = "$$-" . time();

my (@e2nodes, @writeups);
my $make_e2node = sub {
    my ($title, @authors) = @_;
    my $e = $DB->insertNode("$title $stamp", 'e2node', $writer, {}, 1);
    push @e2nodes, $e;
    for my $a (@authors) {
        my $wu = $DB->insertNode("$title $stamp (thing)", 'writeup', $a,
            { parent_e2node => $e, doctext => 'An editor cool test.', wrtype_writeuptype => $thing->{node_id} }, 1);
        $DB->insertIntoNodegroup($DB->getNodeById($e), -1, $wu);
        push @writeups, $wu;
    }
    return $e;
};
my $node     = $make_e2node->('EdCoolTest', $writer, $quiet);
my $nodeshell = $make_e2node->('EdCoolTest shell');
my $max_message = int($DB->sqlSelect('MAX(message_id)', 'message') || 0);

END {
    if ($DB) {
        for my $e (@e2nodes) {
            $DB->sqlDelete('links', "from_node=$e AND linktype=$coollink->{node_id}");
            $DB->removeFromNodegroup($DB->getNode('coolnodes', 'nodegroup'), $e, -1);
        }
        $DB->sqlDelete('message', "message_id > $max_message AND author_user=$eddie->{node_id} AND msgtext LIKE '%EdCoolTest $stamp%'");
        for my $id (@writeups, @e2nodes) {
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 0, 1) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

my $as = sub {
    my ($user, $method, $path) = @_;
    my $u = $DB->getNodeById($user->{node_id}, 'force');
    my %h = (Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}"));
    my $req = $method eq 'POST'
        ? HTTP::Request::Common::POST($path, %h, 'Content-Type' => 'application/json', Content => '{}')
        : HTTP::Request::Common::GET($path, %h);
    my $res = $test->request($req);
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
};
my $on_page_of_cool = sub {
    my ($id) = @_;
    my $r = $as->($member, 'GET', '/api/page_of_cool/coolnodes?limit=20');
    my ($entry) = grep { $_->{node_id} == $id } @{ $r->{coolnodes} || [] };
    return $entry;
};
my $endorsed_by = sub {
    my ($editor, $id) = @_;
    my $r = $as->($member, 'GET', "/api/editor_endorsements?editor=$editor->{node_id}");
    return grep { $_->{node_id} == $id } @{ $r->{endorsements} || [] };
};
my $eddie_told = sub {
    my ($user) = @_;
    return $DB->sqlSelect('COUNT(*)', 'message', "message_id > $max_message AND author_user=$eddie->{node_id} "
        . "AND for_user=$user->{node_id} AND msgtext LIKE " . $DB->quote("%[EdCoolTest $stamp]%editor cooled%"));
};

subtest 'an editor cool reaches Page of Cool, Editor Endorsements and the authors' => sub {
    my $r = $as->($cooler, 'POST', "/api/cool/edcool/$node");
    ok($r->{success}, 'the editor cools the e2node') or diag explain $r;
    is($r->{action}, 'cooled', '... it is cooled');

    my $entry = $on_page_of_cool->($node);
    ok($entry, 'it is on Page of Cool');
    is($entry && $entry->{cooled_by_name}, $cooler->{title}, '... cooled by the editor');
    ok($endorsed_by->($cooler, $node), "it is in the editor's Editor Endorsements");

    is($eddie_told->($writer), 1, 'Cool Man Eddie tells the writeup author');
    is($eddie_told->($quiet), 0, '... but not an author who turned cool notifications off');
};

subtest 'only the editor who cooled it can uncool it' => sub {
    my $s = $as->($other, 'GET', "/api/cool/edcool/$node/status");
    is($s->{edcooled}, 1, 'another editor sees it cooled');
    is($s->{can_uncool}, 0, '... but may not uncool it');
    is($s->{edcooled_by}{title}, $cooler->{title}, '... and sees who cooled it');

    my $r = $as->($other, 'POST', "/api/cool/edcool/$node");
    ok(!$r->{success}, 'their uncool is refused');
    like($r->{error} // '', qr/Only the editor who cooled/, '... with a reason');
    ok($on_page_of_cool->($node), '... and it stays on Page of Cool');

    is($as->($cooler, 'GET', "/api/cool/edcool/$node/status")->{can_uncool}, 1, 'the editor who cooled it may uncool it');
    $r = $as->($cooler, 'POST', "/api/cool/edcool/$node");
    ok($r->{success}, 'and does') or diag explain $r;
    is($r->{action}, 'uncooled', '... it is uncooled');
    ok(!$on_page_of_cool->($node), '... it is off Page of Cool');
    ok(!$endorsed_by->($cooler, $node), '... and out of Editor Endorsements');
};

subtest 'any editor can uncool a nodeshell' => sub {
    ok($as->($cooler, 'POST', "/api/cool/edcool/$nodeshell")->{success}, 'an editor cools a nodeshell');
    is($as->($other, 'GET', "/api/cool/edcool/$nodeshell/status")->{can_uncool}, 1, 'another editor may uncool it');
    my $r = $as->($other, 'POST', "/api/cool/edcool/$nodeshell");
    ok($r->{success}, '... and does') or diag explain $r;
    ok(!$on_page_of_cool->($nodeshell), '... it is off Page of Cool');
};

subtest 'a member who is not an editor cannot cool' => sub {
    my $r = $as->($member, 'POST', "/api/cool/edcool/$node");
    ok(!$r->{success}, 'the cool is refused');
    ok(!$on_page_of_cool->($node), '... and the node is not on Page of Cool');
};

done_testing();
