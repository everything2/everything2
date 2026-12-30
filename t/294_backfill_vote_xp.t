#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 294_backfill_vote_xp.t
#
# jobs/job_backfill_vote_xp.pl (#4880): 1 XP to a writeup's author for each
# upvote they still hold from the window when upvotes gave none.
#
# Runs the job itself against votes placed in a window of their own (February
# 2001, when dev has no votes), and checks:
#   - only upvotes on writeups, inside [from, to), not by the author, count
#   - Guest User and --skip accounts get nothing
#   - the dry run writes nothing and reports XP and level changes
#   - --apply adds to experience only (lasttime untouched), and other
#     processes see the new number
#   - a second --apply is refused
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Application;
use TestSeed;
use Everything::Settings;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/;
};

initEverything('development-docker');

my $APP = $Everything::APP;
ok($DB && $APP, 'Database and application');

my $JOB    = "$FindBin::Bin/../jobs/job_backfill_vote_xp.pl";
my $FROM   = '2001-02-03 00:00:00';
my $TO     = '2001-02-04 00:00:00';
my $MARKER = 'vote_xp_backfill';
my $LASTTIME = '2020-05-06 07:08:09';

my $settings = $DB->getNode('vote settings', 'setting');
ok($settings, "'vote settings' exists");

# Dev only: start without a marker left by an earlier run.
clear_marker();

is($DB->sqlSelect('COUNT(*)', 'vote', "votetime >= '2001-01-01' AND votetime < '2002-01-01'"), 0,
    'dev has no votes of its own in 2001');

# Authors. close_to_level has 95 XP and 5 writeups: 100 XP makes level 1.
my $close_to_level = TestSeed::make_user($DB, $APP, label => 'bxp-lvl', experience => 95,
    numwriteups => 5, lasttime => $LASTTIME);
my $author   = TestSeed::make_user($DB, $APP, label => 'bxp-auth', experience => 1000, lasttime => $LASTTIME);
my $skipped  = TestSeed::make_user($DB, $APP, label => 'bxp-skip', experience => 500, lasttime => $LASTTIME);
my @voters   = map { TestSeed::make_user($DB, $APP, label => "bxp-v$_") } 1 .. 7;
ok($close_to_level && $author && $skipped && @voters == 7, 'made authors and voters');

my $guest = $DB->getNodeById($Everything::CONF->guest_user);
my $guest_xp = $guest->{experience};

my @nodes;
sub writeup_by {
    my ($user) = @_;
    my $title = "Backfill XP Test $user->{title} " . time();
    my $e2node = $DB->insertNode($title, 'e2node', $user, { title => $title });
    my $wu = $DB->insertNode($title, 'writeup', $user, { parent_e2node => $e2node, doctext => 'backfill test' });
    push @nodes, $wu, $e2node;
    return ($wu, $e2node);
}

my ($wu_level, $e2node_level) = writeup_by($close_to_level);
my ($wu_author) = writeup_by($author);
my ($wu_skipped) = writeup_by($skipped);
my ($wu_guest) = writeup_by($author);
$DB->sqlUpdate('node', { author_user => $guest->{node_id} }, "node_id=$wu_guest");

sub vote {
    my ($node_id, $voter, $weight, $when) = @_;
    $DB->sqlInsert('vote', { vote_id => $node_id, voter_user => $voter->{node_id},
        weight => $weight, votetime => $when });
}

my $in = '2001-02-03 12:00:00';
vote($wu_level, $voters[$_], 1, $in) for 0 .. 5;                       # 6 count
vote($wu_author, $voters[0], 1, $FROM);                                 # counts: from is inclusive
vote($wu_author, $voters[1], 1, '2001-02-03 23:59:59');                 # counts
vote($wu_author, $voters[2], -1, $in);                                  # downvote
vote($wu_author, $voters[3], 1, $TO);                                   # to is exclusive
vote($wu_author, $voters[4], 1, '2001-02-02 23:59:59');                 # before the window
vote($wu_author, $author, 1, $in);                                      # the author's own
vote($wu_skipped, $voters[$_], 1, $in) for 0 .. 2;                      # --skip
vote($wu_guest, $voters[$_], 1, $in) for 0 .. 3;                        # Guest User
vote($e2node_level, $voters[6], 1, $in);                                # not a writeup

sub xp { return $DB->sqlSelect('experience', 'user', 'user_id=' . $_[0]{node_id}) }
sub lasttime { return $DB->sqlSelect('lasttime', 'user', 'user_id=' . $_[0]{node_id}) }

sub run_job {
    my (@args) = @_;
    my $cmd = join ' ', 'cd /var/everything && perl -I/var/libraries/lib/perl5 -Iecore', $JOB,
        "--from='$FROM'", "--to='$TO'", "--skip='$skipped->{title}'", @args, '2>&1';
    my $out = `$cmd`;
    return ($out, $? >> 8);
}

subtest 'dry run reports and writes nothing' => sub {
    my ($out, $status) = run_job();
    is($status, 0, 'exits 0') or diag $out;
    like($out, qr/DRY RUN/, 'says it is a dry run');
    like($out, qr/^\s+6 XP\s+\Q$close_to_level->{title}\E\s+\d+\s+level 0 -> 1$/m,
        '6 XP for the six upvotes, and level 0 -> 1');
    like($out, qr/^\s+2 XP\s+\Q$author->{title}\E\s+\d+\s+level \d+$/m,
        '2 XP: from is inclusive, to is exclusive; downvotes, older votes and their own vote left out');
    unlike($out, qr/\Q$skipped->{title}\E\s+\d+\s+level/, '--skip account not given XP');
    like($out, qr/upvotes in window:\s+15$/m, 'counted 15 upvotes on writeups in the window');
    like($out, qr/skipped:\s+.*Guest User 4/, 'Guest User skipped');
    like($out, qr/skipped:\s+.*\Q$skipped->{title}\E 3/, '--skip account skipped');
    like($out, qr/XP to give:\s+8$/m, '8 XP in all');
    like($out, qr/level changes:\s+1$/m, 'one level change');

    is(xp($close_to_level), 95, 'no XP written');
    is(xp($author), 1000, 'no XP written');
    ok(!marker(), 'no marker written');
};

subtest 'apply adds XP once' => sub {
    # Warm this process's cache, as a web worker would be.
    is($DB->getNodeById($close_to_level->{node_id})->{experience}, 95, 'cached copy before');

    my ($out, $status) = run_job('--apply');
    is($status, 0, 'exits 0') or diag $out;
    like($out, qr/applied: 8 XP to 2 of 2 authors/, 'reports what it applied');

    is(xp($close_to_level), 101, '+6');
    is(xp($author), 1002, '+2');
    is(xp($skipped), 500, '--skip account unchanged');
    is($DB->sqlSelect('experience', 'user', "user_id=$guest->{node_id}"), $guest_xp, 'Guest User unchanged');
    is(lasttime($_), $LASTTIME, "$_->{title}: lasttime untouched") for $close_to_level, $author;

    $DB->{cache}->resetCache;    # what the next request does
    is($DB->getNodeById($close_to_level->{node_id})->{experience}, 101, 'other processes see the new XP');
    is($APP->get_blessed_node($DB->getNodeById($close_to_level->{node_id}, 'force'))->level, 1, 'now level 1');

    like(marker() // '', qr/window \Q$FROM\E to \Q$TO\E; applied .* 8 XP to 2 authors/, 'marker recorded');
};

subtest 'a second apply is refused' => sub {
    my ($out, $status) = run_job('--apply');
    isnt($status, 0, 'exits non-zero');
    like($out, qr/already applied/, 'says it was already applied');
    is(xp($close_to_level), 101, 'no more XP');
    is(xp($author), 1002, 'no more XP');

    my ($dry) = run_job();
    like($dry, qr/already applied/, 'the dry run mentions it too');
};

sub marker {
    return Everything::Settings->from_text(scalar $DB->sqlSelect('vars', 'setting', "setting_id=$settings->{node_id}"))->{$MARKER};
}

sub clear_marker {
    my $node = $DB->getNodeById($settings->{node_id}, 'force');
    my $vars = Everything::Settings->of($node) || {};
    return unless exists $vars->{$MARKER};
    delete $vars->{$MARKER};
    Everything::Settings->save($node, $vars);
}

END {
    if ($DB) {
        for my $id (@nodes) {
            $DB->sqlDelete('vote', "vote_id=$id");
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 0, 1) if $n;
        }
        clear_marker() if $settings;
        TestSeed::cleanup($DB);
    }
}

done_testing();
