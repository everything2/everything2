#!/usr/bin/perl
#
# repair_e2links.pl -- ONE-OFF repair. Turns links that the editor saved in its own form,
# <e2link title="foo">bar</e2link>, into the E2 links they were meant to be: [foo|bar].
# Readers see the text of such a link, but it goes nowhere.
#
# It does what convertToE2Syntax in react/components/Editor/E2LinkExtension.js does as a text is
# saved. tests/fixtures/e2links.json holds both to the same answers.
#
# Runs via the maintenance-job facility (cron/run_s3_job.pl; see docs/maintenance-jobs.md):
#   tools/aws/run-fargate-job.sh tools/jobs/repair_e2links.pl              # dry run: lists them
#   tools/aws/run-fargate-job.sh tools/jobs/repair_e2links.pl E2_APPLY=1   # repairs them
#
# Env:
#   E2_APPLY=1     write the repaired texts (otherwise a dry run that changes nothing)
#   E2_AFTER=n     only writeups and drafts with a higher node_id (default 2208000: the editor is newer)
#
# Only document.doctext is written, and only if it's still the text that was read, so a member saving
# at the same moment wins. Edit times and authors aren't touched. Texts are never printed. Running it
# again finds nothing.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Everything;

sub to_e2_links {
  my ($html) = @_;
  my $count = $html =~ s{<e2link(?: title="([^"]*)")?>(.*?)</e2link>}{ one_link($1, $2) }gse;
  return ($html, $count || 0);
}

sub one_link {
  my ($title, $text) = @_;
  my $target = length($title // '') ? $title : $text =~ s/<[^>]*>//gr;
  return '' unless length $target;
  return "[$target]" if $text eq '' || $text eq $target;
  $text =~ s/\[/&#91;/g;
  $text =~ s/\]/&#93;/g;
  return "[$target|$text]";
}

sub run {
  initEverything 'everything';

  my $apply = $ENV{E2_APPLY} ? 1 : 0;
  my $after = $ENV{E2_AFTER} // 2_208_000;
  die "[repair_e2links] E2_AFTER must be a node_id\n" unless $after =~ /\A\d+\z/;

  my $dbh = $DB->getDatabaseHandle();
  local $dbh->{RaiseError} = 1;
  local $dbh->{PrintError} = 0;

  my %type = map { $DB->getType($_)->{node_id} => $_ } qw(writeup draft);
  my $rows = $dbh->selectall_arrayref(
    'SELECT n.node_id, n.type_nodetype, d.doctext FROM node n JOIN document d ON d.document_id = n.node_id
      WHERE n.node_id > ? AND n.type_nodetype IN (' . join(',', sort keys %type) . ")
        AND d.doctext LIKE '%<e2link%' ORDER BY n.node_id", { Slice => {} }, $after);

  my ($links, $repaired, $left) = (0, 0, 0);
  foreach my $row (@$rows) {
    my ($text, $count) = to_e2_links($row->{doctext});
    my $what = "$type{ $row->{type_nodetype} } $row->{node_id}: $count link(s)";
    if (!$count) {
      print "[repair_e2links] $what, left alone: not in the form the editor writes\n";
      $left++;
      next;
    }
    $links += $count;
    print "[repair_e2links] $what\n";
    next unless $apply;

    if ($dbh->do('UPDATE document SET doctext = ?, edittime = edittime WHERE document_id = ? AND BINARY doctext = ?',
        undef, $text, $row->{node_id}, $row->{doctext}) == 1) {
      $DB->{cache}->incrementGlobalVersion({ node_id => $row->{node_id} });
      $repaired++;
    } else {
      print "[repair_e2links] $type{ $row->{type_nodetype} } $row->{node_id}: changed meanwhile, left alone\n";
      $left++;
    }
  }

  printf "[repair_e2links] %d text(s) with %d link(s): %s, %d left alone\n", scalar(@$rows), $links,
    ($apply ? "$repaired repaired" : 'dry run, nothing changed'), $left;
  return $left ? 1 : 0;
}

exit run() unless caller;
1;
