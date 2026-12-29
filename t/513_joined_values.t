#!/usr/bin/perl
use strict;
use warnings;

# New queries give their values as placeholders, not joined into the SQL:
#
#   $DB->sqlSelect('title', 'node', "node_id=$id");           # counted here
#   $DB->sqlSelect('title', 'node', 'node_id=?', '', [$id]);  # not
#
# For a list of values, make the placeholders first, and call them $marks:
#
#   my $marks = join ',', ('?') x @ids;
#   $DB->sqlSelectMany('title', 'node', "node_id IN ($marks)", '', \@ids);
#
# Older code has hundreds of the first kind, which change as each query moves into the class it
# belongs to. t/fixtures/joined_values.txt has how many are left in each file. A number can only go
# down: when it does, this test says what to put in the file.
# It reads the code, so a query put together some other way isn't noticed.

use FindBin;
use File::Find ();
use Test::More;

my $root   = "$FindBin::Bin/..";
my $list   = "$FindBin::Bin/fixtures/joined_values.txt";
my $string = qr/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/s;
my $args   = qr/(?<args>\((?:[^()"']|$string|(?&args))*\))/s;
my $joined = qr/(?:=|<|>|\bLIKE|\bIN\s*\()\s*['"]?\s*(?:['"]\s*\.\s*)?(?!\$marks\b)[\$\@]/i;

sub joined_values
{
  my ($code) = @_;
  $code =~ s/^__(?:END|DATA)__\n.*//ms;
  $code =~ s/^=\w+.*?^=cut$//gms;
  $code =~ s/(?:^|(?<=\s))#(?:\s.*)?$//gm;

  my $count = 0;
  while ($code =~ /->\s*sql(?:Select(?:Many|Hashref)?|Delete|Update)\s*$args/g) {
    my $call = $+{args};
    $count++ if join(' ', $call =~ /$string(?:\s*\.\s*[\$\@]\w*)?/g) =~ $joined;
  }
  while ($code =~ /((?:"\s*(?:SELECT|INSERT|UPDATE|DELETE|REPLACE)\b(?:[^"\\]|\\.)*"|'\s*(?:SELECT|INSERT|UPDATE|DELETE|REPLACE)\b(?:[^'\\]|\\.)*')(?:\s*\.\s*(?:$string|[\$\@][\w>{}\[\]-]+))*)/gs) {
    $count++ if $1 =~ $joined;
  }
  return $count;
}

# What it counts, and what it doesn't
is(joined_values($_->[1]), $_->[0], $_->[2]) foreach (
  [1, q{$DB->sqlSelect('title', 'node', "node_id=$id");},                     'a value in the text'],
  [1, q{$DB->sqlDelete('vote', 'vote_id=' . $id);},                           'a value added to the text'],
  [1, q{$self->DB->sqlUpdate('node', { hits => 1 }, "title='$title'");},      'a quoted value'],
  [1, q{$DB->sqlSelectMany('*', 'node', "node_id IN (" . $ids . ")");},       'a list of values'],
  [1, q{$dbh->prepare("SELECT title FROM node WHERE node_id = $id");},        'a whole query'],
  [0, q{$DB->sqlSelect('title', 'node', 'node_id=?', '', [$id]);},            'placeholders'],
  [0, q{$dbh->do('DELETE FROM vote WHERE vote_id=?', undef, $id);},           'placeholders in a whole query'],
  [0, q{$DB->sqlSelectMany('*', 'node', "node_id IN ($marks)", '', \@ids);},  'placeholders for a list'],
  [0, q{$DB->sqlUpdate('node', { hits => $hits }, 'node_id=?', [$id]);},      'values to store, which are always quoted'],
  [0, q{# $DB->sqlSelect('title', 'node', "node_id=$id");},                   'a comment'],
);

my %allowed;
open my $fh, '<', $list or die "$list: $!";
while (my $line = <$fh>) {
  $allowed{$2} = $1 if $line =~ /^\s*(\d+)\s+(\S+)/;
}
close $fh;

my %found;
File::Find::find({ no_chdir => 1, wanted => sub {
  return unless /\.p[ml]$/;
  open my $in, '<', $_ or die "$_: $!";
  my $count = joined_values(do { local $/ = undef; <$in> });
  close $in;
  $found{ $_ =~ s{^\Q$root\E/}{}r } = $count if $count;
} }, map { "$root/$_" } grep { -d "$root/$_" } qw(ecore tools jobs cron));
cmp_ok(scalar keys %found, '>', 0, 'there is code to read');

my @more = map { "$_ has $found{$_}, was " . ($allowed{$_} || 0) } grep { $found{$_} > ($allowed{$_} || 0) } sort keys %found;
is_deeply(\@more, [], 'no file has more queries with values joined into them')
  or diag 'Give the value as a placeholder instead: see the top of this test.';

my @fewer = grep { ($found{$_} || 0) < $allowed{$_} } sort keys %allowed;
is_deeply(\@fewer, [], 'and the list is up to date')
  or diag "Fewer than before. In t/fixtures/joined_values.txt:\n" . join '', map { $found{$_} ? "  $found{$_} $_\n" : "  remove $_\n" } @fewer;

if ($ENV{JOINED_VALUES_LIST}) { diag "$found{$_} $_" foreach sort keys %found }

done_testing;
