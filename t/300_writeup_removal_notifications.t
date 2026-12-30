#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 300_writeup_removal_notifications.t
#
# Removing a writeup from the writeup page (POST /api/admin/writeup/:id/remove,
# through app.psgi) raises the "editor removed writeup" / "author removed
# writeup" notification for the members who follow removals, and they see who
# removed what and why. An editor can't remove an insured writeup. A writeup in
# a maintenance node costs its author no XP. An author returning their own
# writeup to drafts is logged.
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

my $author = TestSeed::make_user($DB, $APP, label => 'rm-a', password => 'pw', experience => 100);
my $editor = $DB->getNode('genericeditor', 'user');
ok($author && $editor && $APP->get_blessed_node($editor)->is_editor, 'an author and an editor');
my $aid = $author->{node_id};

my $thing = $DB->getNode('thing', 'writeuptype');
my $editor_notif = $DB->getNode('editor removed writeup', 'notification');
my $author_notif = $DB->getNode('author removed writeup', 'notification');
ok($editor_notif && $author_notif, 'both removal notifications exist');

my (@e2nodes, @writeups);
my $stamp = "$$-" . time();
my $make_writeup = sub {
    my ($e2node_id) = @_;
    my $e2 = $DB->getNodeById($e2node_id);
    my $id = $DB->insertNode("$e2->{title} (thing)", 'writeup', $author,
        { parent_e2node => $e2node_id, doctext => 'A writeup for the removal test.', wrtype_writeuptype => $thing->{node_id} }, 1);
    $DB->insertIntoNodegroup($DB->getNodeById($e2node_id), -1, $id);
    push @writeups, $id;
    return $id;
};
my $e2node = $DB->insertNode("RemovalTest $stamp", 'e2node', $author, {}, 1);
push @e2nodes, $e2node;
my ($by_editor, $by_author, $insured) = map { $make_writeup->($e2node) } 1 .. 3;

my $first_notified = int($DB->sqlSelect('MAX(notified_id)', 'notified') || 0);
my $first_seclog   = int($DB->sqlSelect('MAX(seclog_id)', 'seclog') || 0);

END {
    if ($DB) {
        $DB->sqlDelete('notified', "notified_id > $first_notified AND args LIKE '%\"author_id\":$aid%'") if $aid;
        $DB->sqlDelete('seclog', "seclog_id > $first_seclog AND seclog_details LIKE '%RemovalTest $stamp%'");
        for my $id (@writeups, @e2nodes) {
            $DB->sqlDelete('draft', "draft_id=$id");
            $DB->sqlDelete('links', "from_node=$id OR to_node=$id");
            $DB->sqlDelete('nodenote', "nodenote_nodeid=$id");
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 0, 1) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

my $cookie_for = sub {
    my ($uid) = @_;
    my $u = $DB->getNodeById($uid, 'force');
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
};
my $remove = sub {
    my ($as, $wu, $reason) = @_;
    my $res = $test->request(HTTP::Request::Common::POST("/api/admin/writeup/$wu/remove",
        Cookie => $cookie_for->($as), 'Content-Type' => 'application/json',
        Content => encode_json({ defined $reason ? (reason => $reason) : () })));
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
};
my $notified = sub {
    my ($notif, $wu) = @_;
    my $row = $DB->sqlSelectHashref('*', 'notified',
        "notified_id > $first_notified AND notification_id=$notif->{node_id} AND args LIKE '%\"writeup_id\":$wu%'");
    return $row ? { %$row, args => decode_json($row->{args}) } : undef;
};
# What a member who follows both removal notifications sees
my $follower_sees = sub {
    my $vars = { settings => encode_json({ notifications => { $editor_notif->{node_id} => 1, $author_notif->{node_id} => 1 } }) };
    my $root = $APP->get_blessed_node({ %{ $DB->getNode('root', 'user') }, vars => Everything::Settings->to_text($vars) });
    return join "\n", map { $_->{text} } @{ $root->notifications };
};
my $xp = sub { $DB->sqlSelect('experience', 'user', "user_id=$aid") };
my $type_of = sub { $DB->getNodeById($_[0], 'force')->{type}{title} };

subtest 'an editor removing a writeup notifies the members who follow removals' => sub {
    my $before = $xp->();
    my $r = $remove->($editor->{node_id}, $by_editor, 'needs a rewrite');
    ok($r->{success}, 'the editor removes the writeup') or diag explain $r;
    is($type_of->($by_editor), 'draft', '... it is back in drafts');
    is($xp->(), $before - 5, '... the author loses the 5 XP publishing gave');

    my $n = $notified->($editor_notif, $by_editor);
    ok($n, '... an "editor removed writeup" notification is raised');
    is($n->{args}{editor_id}, $editor->{node_id}, '... naming the editor');
    is($n->{args}{author_id}, $aid, '... and the author');
    is($n->{args}{reason}, 'needs a rewrite', '... and the reason');

    my $expected = "[genericeditor[user]] removed [RemovalTest $stamp] by [" . $author->{title} . '[user]]: needs a rewrite';
    like($follower_sees->(), qr/\Q$expected\E/,
        'a member who follows removals sees who removed what, and why');
};

subtest 'an author returning their own writeup notifies followers and is logged' => sub {
    my $r = $remove->($aid, $by_author);
    ok($r->{success}, 'the author removes their writeup') or diag explain $r;
    ok($notified->($author_notif, $by_author), '... an "author removed writeup" notification is raised');
    ok(!$notified->($editor_notif, $by_author), '... and no "editor removed" one');
    my $expected = '[' . $author->{title} . "[user]] removed [RemovalTest $stamp]";
    like($follower_sees->(), qr/\Q$expected\E/,
        'a member who follows removals sees it');
    ok($DB->sqlSelect('seclog_id', 'seclog',
        "seclog_id > $first_seclog AND seclog_details LIKE " . $DB->quote("%returned \"RemovalTest $stamp (thing)\" to drafts%")),
        '... and the removal is in the security log');
};

subtest 'an editor cannot remove an insured writeup' => sub {
    my $insured_status = $DB->getNode('insured', 'publication_status');
    $DB->sqlUpdate('draft', { publication_status => $insured_status->{node_id} }, "draft_id=$insured");
    is($DB->sqlSelect('publication_status', 'draft', "draft_id=$insured"), $insured_status->{node_id}, 'the writeup is insured');
    my $r = $remove->($editor->{node_id}, $insured, 'trying anyway');
    ok(!$r->{success}, 'the removal is refused');
    like($r->{error} // '', qr/insured/i, '... because the writeup is insured');
    is($type_of->($insured), 'writeup', '... and it is still published');
    ok(!$notified->($editor_notif, $insured), '... with no notification');
};

subtest 'a writeup in a maintenance node costs its author no XP' => sub {
    # Dev has none of prod's maintenance nodes, so list a test e2node as one (the app runs in this process)
    my $maint = $DB->insertNode("RemovalTest maint $stamp", 'e2node', $author, {}, 1);
    push @e2nodes, $maint;
    local $Everything::CONF->{maintenance_nodes} = [$maint];
    ok($APP->node_by_id($maint)->is_maintenance, 'a maintenance e2node');
    my $wu = $make_writeup->($maint);
    my $before = $xp->();
    my $r = $remove->($editor->{node_id}, $wu, 'maintenance cleanup');
    ok($r->{success}, 'the editor removes it') or diag explain $r;
    is($xp->(), $before, '... and the author keeps their XP');
};

my $republished = $DB->getNodeById($by_editor, 'force');
$DB->sqlUpdate('node', { type_nodetype => $DB->getType('writeup')->{node_id} }, "node_id=$by_editor");
$DB->getCache->removeNode($republished);
unlike($follower_sees->(), qr/needs a rewrite/, 'once the writeup is back, the removal notification no longer shows');
$DB->sqlUpdate('node', { type_nodetype => $DB->getType('draft')->{node_id} }, "node_id=$by_editor");
$DB->getCache->removeNode($DB->getNodeById($by_editor, 'force'));

done_testing();
