#!/usr/bin/perl -w

# Several processes adding to one group at the same moment: everything they add is in it. Two
# members publishing into the same e2node is the everyday case.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use Time::HiRes qw(time);
use WriteTest;

my $t = WriteTest->new('at once') or plan skip_all => 'app.psgi unavailable';
my ($PROCESSES, $EACH) = (5, 5);

my $group = $t->node('a busy topic', 'e2node', $t->root);
my @nodes = map { $t->node("number $_", 'e2node', $t->root) } 1 .. $PROCESSES * $EACH;

# Each process has its own database connection, as the app's workers do, and waits for the start
my $add = 'use Everything; use Time::HiRes qw(time sleep); initEverything("everything"); my ($start, $group, @nodes) = @ARGV; '
    . 'sleep($start - time) if $start > time; $DB->insertIntoNodegroup($group, -1, $_) for @nodes;';
my $start = time + 4;
my @running = map {
    my @part = @nodes[ $_ * $EACH .. ($_ + 1) * $EACH - 1 ];
    open(my $out, '-|', $^X, (map { "-I$_" } @INC), '-e', $add, $start, $group, @part) or die "perl: $!";
    $out;
} 0 .. $PROCESSES - 1;
for my $out (@running) { 1 while <$out>; ok(close $out, 'a process adds its nodes') }

is($t->count('nodegroup', "nodegroup_id=$group"), scalar @nodes, 'every node is in the group');
is($t->field('COUNT(DISTINCT node_id)', 'nodegroup', "nodegroup_id=$group"), scalar @nodes, '  once');

done_testing();
