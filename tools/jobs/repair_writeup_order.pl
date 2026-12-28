#!/usr/bin/perl
#
# repair_writeup_order.pl -- ONE-OFF repair. From 2026-06-18 until #5070 was fixed, a writeup published in
# an e2node that already had some went to the top instead of the end. This puts those where they belong.
#
# It only touches an order that's exactly what the bug makes: the newest writeups are on top, latest first;
# they were the last to be added; and everything else is in the usual order (Everything::Node::e2node's
# usual_order). Any other order could be an editor's choice, so it's left alone, as is an e2node whose
# order is locked, that has been reordered since that's been logged (#5071), or that has a Webster 1913 entry,
# which the bug didn't affect.
#
# Runs via the maintenance-job facility (cron/run_s3_job.pl; see docs/maintenance-jobs.md):
#   tools/aws/run-fargate-job.sh tools/jobs/repair_writeup_order.pl              # dry run: lists them
#   tools/aws/run-fargate-job.sh tools/jobs/repair_writeup_order.pl E2_APPLY=1   # puts them right
#
# Each one it changes is in the security log under "Writeup reorderings", with the order it had. Running it
# again finds nothing.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Everything;
use Everything::SecurityLog qw(SECLOG_WRITEUP_REORDER);

my $BROKE = '2026-06-18';

# Is this what the bug makes of the usual order? $usual is its writeups in that order ({ id, new, added }:
# published since the bug, and where it came in the order of being added), $now the ids as they are.
sub is_the_bug {
  my ($usual, $now) = @_;
  return 0 unless @$usual > 1 && @$usual == @$now;
  return 0 if grep { $usual->[$_]{added} < $usual->[$_ - 1]{added} } 1 .. $#$usual;

  # Some were there; then some went on top, one by one; then, once it was fixed, some went at the end
  foreach my $from (grep { $usual->[$_]{new} } 1 .. $#$usual) {
    foreach my $to ($from .. $#$usual) {
      my @made = (reverse(@$usual[$from .. $to]), @$usual[0 .. $from - 1], @$usual[$to + 1 .. $#$usual]);
      return 1 if join(' ', map { $_->{id} } @made) eq join(' ', @$now);
    }
  }
  return 0;
}

sub run {
  initEverything 'everything';
  my $apply = $ENV{E2_APPLY} ? 1 : 0;
  my $dbh = $DB->getDatabaseHandle();
  local $dbh->{RaiseError} = 1;

  my $root = $APP->node_by_name('root', 'user');
  my $lede = $DB->getNode('lede', 'writeuptype')->{node_id};
  my $webster = $DB->getNode('Webster 1913', 'user')->{node_id};
  my $candidates = $dbh->selectcol_arrayref('SELECT DISTINCT parent_e2node FROM writeup WHERE publishtime >= ? ORDER BY 1', undef, $BROKE);

  my %count = (wrong => 0, repaired => 0, left => 0);
  foreach my $id (@$candidates) {
    my $e2node = $APP->node_by_id($id) or next;
    next unless $e2node->type->title eq 'e2node';
    my ($usual, $now) = ($e2node->usual_order, $e2node->writeup_order);
    next if join(' ', @$usual) eq join(' ', @$now);

    my $rows = $dbh->selectall_hashref('SELECT ng.node_id AS id, publishtime >= ? AS new, nodegroup_rank AS added,
        wrtype_writeuptype = ? AS is_lede, author_user = ? AS is_webster
      FROM nodegroup ng JOIN writeup ON writeup_id = ng.node_id JOIN node n ON n.node_id = ng.node_id
      WHERE nodegroup_id = ?', 'id', undef, $BROKE, $lede, $webster, $id);
    my $why = $e2node->NODEDATA->{orderlock_user} ? 'the order is locked'
      : $DB->sqlSelect('seclog_id', 'seclog', "seclog_subject = $id AND seclog_event = " . SECLOG_WRITEUP_REORDER, 'LIMIT 1') ? 'it has been reordered since'
      : (grep { $_->{is_webster} || ($_->{is_lede} && $_->{new}) } values %$rows) ? 'it has a Webster 1913 entry or a new lede'
      : !is_the_bug([@$rows{@$usual}], $now) ? "it isn't what the bug makes"
      : undef;
    if ($why) {
      print "[repair_writeup_order] e2node $id left alone: $why\n";
      $count{left}++;
      next;
    }

    print "[repair_writeup_order] e2node $id: @$now => @$usual\n";
    $count{wrong}++;
    next unless $apply;
    $count{repaired}++ if $e2node->reorder($root, $usual, 'Put right after new writeups went to the top (#5070)');
  }

  printf "[repair_writeup_order] %d e2node(s) with new writeups, %d out of order because of the bug: %s, %d left alone\n",
    scalar(@$candidates), $count{wrong}, ($apply ? "$count{repaired} put right" : 'dry run, nothing changed'), $count{left};
  return $count{wrong} == $count{repaired} || !$apply ? 0 : 1;
}

exit run() unless caller;
1;
