#!/usr/bin/env perl
#
# job_backfill_vote_xp.pl
#
# One-time catch-up for #4880. An upvote stopped giving the writeup's author
# their 1 XP when writeup pages moved to React, and started again with #4865.
# This gives each author 1 XP for every upvote they still hold that was cast in
# between. The default window:
#
#   from 2025-12-20 22:45 UTC  The React writeup page (/api/vote, no XP) was
#                              deployed by ~22:30; no votes from 20:00 to 23:08.
#                              Before it, votes went through castVote, which
#                              gave XP.
#   to   2026-12-09 19:35 UTC  The #4865 fix was deployed by ~19:31; no votes
#                              from 19:15 to 19:42.
#
# Until jQuery was retired (deployed 2026-01-10 00:16 UTC) the Blind Voting Booth
# still voted through castVote, so an upvote cast there in those three weeks
# already gave XP and is counted again here. The vote rows can't tell them apart.
# --from='2026-01-10 00:20:00' leaves out those three weeks (~335 upvotes).
#
# What counts: a vote row on a writeup with weight > 0 and votetime in
# [--from, --to), not cast by the author. Changing a vote deletes the row and
# inserts a new one, so a vote changed after the fix has its new votetime and
# was rewarded by the fixed code; it isn't counted here.
#
# Skipped: Guest User, the system and publish-as accounts (everyone, Virgil,
# Webster 1913, EDB, Klaproth, Cool Man Eddie, Giant Teddy Bear) and any author
# that isn't a user. Add more with --skip=<title> (repeatable).
#
# Writes: only user.experience, added in the database (add_xp in
# Everything::Node::user), never whole user rows, so user.lasttime and everything else
# is left alone. The other workers reload each changed user.
#
# Runs once: --apply records what it did under the 'vote_xp_backfill' key of
# the 'vote settings' setting before it starts, and refuses to apply while that
# key is there. The dry run reports the key if it's present.
#
# Usage (inside the heavyjob Fargate container or dev shell):
#
#   perl jobs/job_backfill_vote_xp.pl                  # dry run: XP per author, level changes
#   perl jobs/job_backfill_vote_xp.pl --apply          # write
#   perl jobs/job_backfill_vote_xp.pl --from='2026-01-10 00:20:00'
#
# Times are UTC, as votetime is stored.

use strict;
use warnings;
use lib qw(/var/libraries/lib/perl5);
use lib qw(/var/everything/ecore);
use Everything;
use Getopt::Long;
use POSIX qw(strftime);

$| = 1;

my $MARKER_KEY = 'vote_xp_backfill';
my @DEFAULT_SKIP = ('Guest User', 'everyone', 'Virgil', 'Webster 1913', 'EDB',
                    'Klaproth', 'Cool Man Eddie', 'Giant Teddy Bear');

my $from  = '2025-12-20 22:45:00';
my $to    = '2026-12-09 19:35:00';
my $apply = 0;
my $chunk = 200_000;
my @extra_skip;
GetOptions(
    'from=s'  => \$from,
    'to=s'    => \$to,
    'apply'   => \$apply,
    'chunk=i' => \$chunk,
    'skip=s'  => \@extra_skip,
) or die "Usage: $0 [--from='YYYY-MM-DD HH:MM:SS'] [--to=...] [--skip=<user title>] [--apply]\n";

for ($from, $to) {
    die "Times must look like 'YYYY-MM-DD HH:MM:SS': $_\n"
        unless /\A\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\z/;
}
die "--from must be before --to\n" unless $from lt $to;
die "--chunk must be positive\n" unless $chunk > 0;

initEverything 'everything';

my $DB  = $Everything::DB;
my $APP = $Everything::APP;
my $dbh = $DB->{dbh};

my $writeup_type = $DB->getType('writeup') or die "No 'writeup' nodetype\n";
my $settings     = $DB->getNode('vote settings', 'setting') or die "No 'vote settings' setting\n";

print "=== Upvote XP backfill (#4880) ===\n";
print "  mode:   ", ($apply ? 'APPLY' : 'DRY RUN (no writes; --apply to write)'), "\n";
print "  window: $from to $to UTC\n";

my $marker = current_marker();
if (defined $marker) {
    print "  already applied: $marker\n";
    die "Refusing to apply twice. Remove the '$MARKER_KEY' key from 'vote settings' only if you're sure.\n"
        if $apply;
}

# Accounts that get nothing.
my %skip_id = ($Everything::CONF->guest_user => 'Guest User');
for my $title (@DEFAULT_SKIP, @extra_skip) {
    my $account = $DB->getNode($title, 'user') or next;
    $skip_id{$account->{node_id}} = $title;
}

# Upvotes per author, a range of writeup ids at a time (vote has no index on
# votetime; its primary key starts with vote_id).
my ($min_id, $max_id) = $dbh->selectrow_array('SELECT MIN(vote_id), MAX(vote_id) FROM vote');
my (%upvotes, %skipped);
my $counted = 0;
if (defined $min_id) {
    my $sth = $dbh->prepare(q{
        SELECT n.author_user, COUNT(*)
          FROM vote v
          JOIN node n ON n.node_id = v.vote_id
         WHERE v.vote_id BETWEEN ? AND ?
           AND n.type_nodetype = ?
           AND v.weight > 0
           AND v.votetime >= ? AND v.votetime < ?
           AND v.voter_user <> n.author_user
         GROUP BY n.author_user
    });
    for (my $lo = $min_id; $lo <= $max_id; $lo += $chunk) {
        $sth->execute($lo, $lo + $chunk - 1, $writeup_type->{node_id}, $from, $to);
        while (my ($author_id, $count) = $sth->fetchrow_array) {
            $counted += $count;
            if ($skip_id{$author_id}) {
                $skipped{$skip_id{$author_id}} += $count;
            } else {
                $upvotes{$author_id} += $count;
            }
        }
    }
}

# What each author would get, and whose level would change.
my @plan;
for my $author_id (keys %upvotes) {
    my $author = $DB->getNodeById($author_id, 'force');
    unless ($author && $author->{type}{title} eq 'user') {
        $skipped{'(not a user)'} += $upvotes{$author_id};
        next;
    }
    my $xp     = $upvotes{$author_id};
    my $before = $APP->get_blessed_node($author)->level;
    my $after  = $APP->get_blessed_node({ %$author, experience => ($author->{experience} || 0) + $xp })->level;
    push @plan, { user => $author, xp => $xp, before => $before, after => $after };
}
@plan = sort { $b->{xp} <=> $a->{xp} || $a->{user}{node_id} <=> $b->{user}{node_id} } @plan;

my $total_xp = 0;
$total_xp += $_->{xp} for @plan;
my @levelling = grep { $_->{after} != $_->{before} } @plan;

print "\n=== XP per author ===\n";
for my $p (@plan) {
    printf "  %6d XP  %-40s %d  level %d%s\n", $p->{xp}, $p->{user}{title}, $p->{user}{node_id},
        $p->{before}, ($p->{after} != $p->{before} ? " -> $p->{after}" : '');
}

print "\n=== Level changes ===\n";
printf "  %s (%d): level %d -> %d\n", $_->{user}{title}, $_->{user}{node_id}, $_->{before}, $_->{after}
    for @levelling;
print "  (none)\n" unless @levelling;

print "\n=== Summary ===\n";
print "  upvotes in window:  $counted\n";
printf "  skipped:            %s\n", join(', ', map { "$_ $skipped{$_}" } sort keys %skipped) || 'none';
print "  authors:            ", scalar(@plan), "\n";
print "  XP to give:         $total_xp\n";
print "  level changes:      ", scalar(@levelling), "\n";

unless ($apply) {
    print "\n  (dry run: nothing written)\n";
    exit 0;
}

# Record the run before writing, so a run that stops partway still can't be
# repeated over the top of itself.
my $started = strftime('%Y-%m-%d %H:%M:%S', gmtime);
set_marker("window $from to $to; started $started UTC; $total_xp XP to " . scalar(@plan) . ' authors');

my ($given, $authors_done) = (0, 0);
for my $p (@plan) {
    if ($APP->get_blessed_node($p->{user})->add_xp($p->{xp})) {
        $given += $p->{xp};
        $authors_done++;
    } else {
        warn "  could not add $p->{xp} XP to $p->{user}{title} ($p->{user}{node_id})\n";
    }
}

my $finished = strftime('%Y-%m-%d %H:%M:%S', gmtime);
set_marker("window $from to $to; applied $finished UTC; $given XP to $authors_done authors");

print "\n  applied: $given XP to $authors_done of ", scalar(@plan), " authors\n";
exit($authors_done == @plan ? 0 : 1);

# The marker as stored now (not a cached copy).
sub current_marker {
    my $vars = $DB->sqlSelect('vars', 'setting', 'setting_id=' . int($settings->{node_id})) // '';
    my %vars = $APP->getVarHashFromStringFast($vars);
    my $value = $vars{$MARKER_KEY};
    return (defined $value && $value =~ /\S/) ? $value : undef;
}

sub set_marker {
    my ($value) = @_;
    my $node = $DB->getNodeById($settings->{node_id}, 'force');
    my $vars = Everything::getVars($node) || {};
    $vars->{$MARKER_KEY} = $value;
    Everything::setVars($node, $vars);
    die "Could not record the '$MARKER_KEY' marker; stopping\n"
        unless current_marker();
    return;
}
