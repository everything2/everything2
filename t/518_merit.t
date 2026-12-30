#!/usr/bin/perl -w
# Everything::Merit: the average reputation of the middle half of someone's writeups.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", '/var/libraries/lib/perl5';

use List::Util qw(sum);
use Test::More;
use Everything;
use Everything::Merit;
use WriteTest;

my $t = WriteTest->new;

# The slow way: four of each, so that a quarter of them is always a whole number
sub middle_half {
    my ($writeups) = @_;
    my @each = map { ($_) x (4 * $writeups->{$_}) } sort { $a <=> $b } keys %$writeups;
    my $quarter = @each / 4;
    return sum(@each[ $quarter .. $#each - $quarter ]) / (@each / 2);
}

subtest 'the middle half' => sub {
    my %of = (
        'one writeup'                    => { 7 => 1 },
        'two'                            => { 1 => 1, 5 => 1 },
        'four'                           => { -10 => 1, 2 => 1, 4 => 1, 100 => 1 },
        'most the same'                  => { 3 => 10, 90 => 1 },
        'most the same, with both kinds' => { -5 => 1, 3 => 10, 90 => 1 },
        'a number four does not divide'  => { -2 => 2, 0 => 3, 1 => 1, 8 => 3 },
        'nothing but bad ones'           => { -9 => 2, -4 => 5, -1 => 2 },
    );
    cmp_ok(abs(Everything::Merit->of($of{$_}) - middle_half($of{$_})), '<', 1e-9, $_) for sort keys %of;
    is(Everything::Merit->of({ -10 => 1, 2 => 1, 4 => 1, 100 => 1 }), 3, 'the best and the worst do not count');
    is(Everything::Merit->of({}), 0, 'none at all');
};

subtest 'every day' => sub {
    my $member = $t->member();
    my @written = map { $t->writeup($t->node("merit $_", 'e2node'), $member) } 1 .. 4;
    my @reputation = (2, 4, 6, 40);
    $DB->sqlUpdate('node', { reputation => $reputation[$_] }, "node_id=$written[$_]") for 0 .. 3;
    my $merit = sub { return $DB->sqlSelect('merit', 'user', "user_id=$member") };
    my $seen  = $DB->sqlSelect('lasttime', 'user', "user_id=$member");

    cmp_ok(Everything::Merit->recalculate, '>=', 1, 'it says how many changed');
    is($merit->(), 5, 'theirs is what the middle two have');
    is($DB->sqlSelect('lasttime', 'user', "user_id=$member"), $seen, 'when they were last here is as it was');

    my @saved;
    my $save = Everything::NodeBase->can('updateNode');
    no warnings 'redefine';    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    local *Everything::NodeBase::updateNode = sub { push @saved, $_[1]{node_id}; return $save->(@_) };
    Everything::Merit->recalculate;
    is(scalar(grep { $_ == $member } @saved), 0, 'the next day it is the same, so they are not saved');
};

done_testing();
