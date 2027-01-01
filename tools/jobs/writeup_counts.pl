#!/usr/bin/perl
#
# writeup_counts.pl -- ONE-OFF (#5220). Brings the saved number of writeups (user.numwriteups, and the
# setting of the same name) up to date for everyone whose saved one is wrong. It used to be counted when
# somebody opened their homenode; now it's kept right as writeups come and go, and this is the starting point.
#
# Runs via the maintenance-job facility (cron/run_s3_job.pl; see docs/maintenance-jobs.md):
#   tools/aws/run-fargate-job.sh tools/jobs/writeup_counts.pl              # dry run: counts only
#   tools/aws/run-fargate-job.sh tools/jobs/writeup_counts.pl E2_APPLY=1   # saves them
#
# Someone's level depends on it, so the dry run says how many levels would change. Names are never printed.
# Running it again is safe.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Everything;
use Everything::Settings;

initEverything 'everything';

my $apply = $ENV{E2_APPLY} ? 1 : 0;
my $dbh = $DB->getDatabaseHandle();
local $dbh->{RaiseError} = 1;
local $dbh->{PrintError} = 0;

# The way recount_writeups counts, for everyone at once
my @maintenance = (@{ $Everything::CONF->maintenance_nodes }, 0);
my %count = map { @$_ } @{ $dbh->selectall_arrayref('SELECT author_user, COUNT(*) FROM node
  WHERE type_nodetype = ? AND node_id NOT IN (SELECT node_id FROM nodegroup WHERE nodegroup_id IN (' . join(',', ('?') x @maintenance) . '))
  GROUP BY author_user', undef, $DB->getType('writeup')->{node_id}, @maintenance) };

my (%n, $last);
$last = 0;
while (my @rows = @{ $dbh->selectall_arrayref('SELECT user_id, numwriteups, vars, experience FROM user JOIN setting ON setting_id = user_id
  WHERE user_id > ? ORDER BY user_id LIMIT 2000', undef, $last) })
{
  foreach my $row (@rows)
  {
    my ($id, $column, $vars, $xp) = @$row;
    $last = $id;
    $n{accounts}++;
    my $saved = Everything::Settings->from_text($vars)->{numwriteups} || 0;
    $saved = $saved =~ /\A\s*(\d+)/ ? $1 : 0;
    my $right = $count{$id} || 0;
    next if $saved == $right && ($column || 0) == $right;

    $n{wrong}++;
    $n{'too low'}++  if $saved < $right;
    $n{'too high'}++ if $saved > $right;
    my $user = $APP->node_by_id($id) or next;
    next if $user->is_guest;
    my ($from, $to) = map { $user->level_for($xp, $_) } $saved, $right;
    $n{ $to > $from ? 'levels up' : 'levels down' }++ if $to != $from;
    $user->recount_writeups if $apply;
  }
}

print "[writeup_counts] $_: " . ($n{$_} || 0) . "\n" for 'accounts', 'wrong', 'too low', 'too high', 'levels up', 'levels down';
print '[writeup_counts] ' . ($apply ? 'saved' : 'dry run: nothing was saved') . "\n";
