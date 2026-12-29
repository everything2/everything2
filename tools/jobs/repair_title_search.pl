#!/usr/bin/perl
#
# repair_title_search.pl -- puts the words that titles are searched by (the searchwords table) in line with the
# titles. Until #5084 they were only written when a node was made, so one that was retitled is found by the words
# it no longer has and not by the new ones.
#
# Two passes: words that aren't in their node's title, or whose node is gone, are deleted; then words that are in a
# title and not in the table are added.
#
# Runs via the maintenance-job facility (cron/run_s3_job.pl; see docs/maintenance-jobs.md):
#   tools/aws/run-fargate-job.sh tools/jobs/repair_title_search.pl              # dry run: counts, and the ids of some
#   tools/aws/run-fargate-job.sh tools/jobs/repair_title_search.pl E2_APPLY=1   # puts them right
#
# It's safe to stop and to run again: a second run finds nothing.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Everything;
use Everything::Search;

my $ROWS     = 5000;    # read at a time
my $EXAMPLES = 15;

# Rows of $table from id $first on (up to $last if there is one), a batch at a time
sub each_batch {
  my ($select, $table, $id, $first, $last, $do) = @_;
  my $dbh = $DB->getDatabaseHandle();
  while (1) {
    my $rows = $dbh->selectall_arrayref(
      "SELECT $select FROM $table WHERE $id >= ?" . (defined $last ? ' AND ' . $id . ' <= ' . int($last) : '')
      . " ORDER BY $id LIMIT $ROWS", { Slice => {} }, $first);
    return unless @$rows;
    $do->($rows);
    $first = $rows->[-1]{id} + 1;
  }
  return;
}

# As the node is now: it can have been retitled, or its words written, since its batch was read
sub add_missing {
  my ($id) = @_;
  my $dbh = $DB->getDatabaseHandle();
  my ($title) = $dbh->selectrow_array('SELECT title FROM node WHERE node_id = ?', undef, $id);
  my @words = Everything::Search->words($title) or return;
  my %has = map { $_ => 1 } @{ $dbh->selectcol_arrayref(
    'SELECT word FROM searchwords WHERE word IN (' . join(',', map { $dbh->quote($_) } @words) . ') AND node_id = ?', undef, $id) };
  Everything::Search->add_words($id, grep { !$has{$_} } @words);
  return;
}

# For the tests: only the nodes from $first to $last
sub run {
  my ($first, $last) = @_;
  my $apply = $ENV{E2_APPLY} ? 1 : 0;
  my $dbh = $DB->getDatabaseHandle();
  local $dbh->{RaiseError} = 1;
  my %count = (nodes => 0, retitled => 0, wrong => 0, gone => 0, missing => 0);

  my $of_nodes = defined $first ? '(SELECT * FROM searchwords WHERE node_id BETWEEN ' . int($first) . ' AND ' . int($last) . ')' : 'searchwords';
  each_batch('s.id AS id, s.word, n.node_id, n.title', "$of_nodes s LEFT JOIN node n ON n.node_id = s.node_id", 's.id', 0, undef, sub {
    my ($rows) = @_;
    my (@delete, %words);
    foreach my $row (@$rows) {
      if (!defined $row->{node_id}) { $count{gone}++; push @delete, $row->{id}; next }
      my $words = $words{$row->{node_id}} ||= { map { $_ => 1 } Everything::Search->words($row->{title}) };
      next if $words->{$row->{word} // ''};
      $count{wrong}++;
      push @delete, $row->{id};
    }
    $dbh->do('DELETE FROM searchwords WHERE id IN (' . join(',', @delete) . ')') if $apply && @delete;
  });

  each_batch('node_id AS id, title', 'node', 'node_id', $first // 0, $last, sub {
    my ($nodes) = @_;
    my %words = map { $_->{id} => [ Everything::Search->words($_->{title}) ] } @$nodes;
    my @pairs = map { my $id = $_; map { '(' . $dbh->quote($_) . ",$id)" } @{ $words{$id} } } keys %words;
    my %has;
    while (my @some = splice(@pairs, 0, 2000)) {
      $has{$_->[1]}{$_->[0]} = 1 foreach @{ $dbh->selectall_arrayref(
        'SELECT word, node_id FROM searchwords WHERE (word, node_id) IN (' . join(',', @some) . ')') };
    }
    foreach my $node (@$nodes) {
      $count{nodes}++;
      my @missing = grep { !$has{$node->{id}}{$_} } @{ $words{$node->{id}} } or next;
      $count{missing} += @missing;
      print "[repair_title_search] node $node->{id} can't be found by " . @missing . " words of its title\n" if $count{retitled}++ < $EXAMPLES;
      add_missing($node->{id}) if $apply;
    }
  });

  printf "[repair_title_search] %d nodes: %d can't be found by %d words of their title, %d words aren't in their node's title, %d are of nodes that are gone. %s\n",
    @count{qw(nodes retitled missing wrong gone)}, $apply ? 'Put right.' : 'Dry run, nothing changed.';
  return \%count;
}

unless (caller) {
  initEverything 'everything';
  binmode STDOUT, ':encoding(UTF-8)';
  run();
}
1;
