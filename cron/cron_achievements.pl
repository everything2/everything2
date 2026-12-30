#!/usr/bin/perl -w
#
# cron_achievements.pl
#
# Checks achievements for members and awards any they qualify for. The checks after a
# vote, a C!, a publish and so on cover most of it; this is the safety net for
# everything else (and for checks a future change forgets to make).
#
#   (no arguments)   members seen in the last two days. Runs daily from the cron sidecar.
#   --all-dry-run    every member who could have earned anything; reports what would be
#                    awarded and changes nothing
#   --all            the same, and awards it (the one-off backfill for #4866)
#
# Only reads user.lasttime; never writes it.
#
# On demand in prod: ops/cron-runner.rb --job cron_achievements --extra --all-dry-run
#                      --task-family e2heavyjob-family

use strict;
use lib qw(/var/everything/ecore);
use lib qw(/var/libraries/lib/perl5);
use Everything;
use Everything::Achievements;
use Getopt::Long;

$| = 1;

my ( $all, $all_dry_run );
GetOptions( 'all' => \$all, 'all-dry-run' => \$all_dry_run )
  or die "Usage: $0 [--all | --all-dry-run]\n";

initEverything 'everything';

my $dry_run = $all_dry_run ? 1 : 0;
my $sql =
  ( $all || $all_dry_run )
  ? 'SELECT user_id FROM user WHERE experience <> 0 OR karma <> 0 OR GP <> 0'
  . ' UNION SELECT DISTINCT voter_user FROM vote ORDER BY 1'
  : 'SELECT user_id FROM user WHERE lasttime >= NOW() - INTERVAL 2 DAY ORDER BY user_id';

my $users = $DB->{dbh}->selectcol_arrayref($sql) || [];
printf "Checking achievements for %d members%s\n", scalar @$users, $dry_run ? ' (dry run)' : '';

my ( $checked, $members_awarded, %by_title ) = ( 0, 0 );
foreach my $user_id (@$users) {
  my $awarded = Everything::Achievements->check( $user_id, { dry_run => $dry_run } );
  if (@$awarded) {
    $members_awarded++;
    $by_title{ $DB->getNodeById($_)->{title} }++ for @$awarded;
  }
  printf "  %d of %d checked\n", $checked, scalar @$users if ++$checked % 1000 == 0;
}

my $total = 0;
$total += $_ for values %by_title;
printf "%s %d achievements to %d members\n", $dry_run ? 'Would award' : 'Awarded', $total, $members_awarded;
printf "  %-22s %d\n", $_, $by_title{$_} for sort keys %by_title;
