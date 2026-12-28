#!/usr/bin/perl
# New writeups that went to the top of their e2node are put where they belong, and no other order is
# touched (tools/jobs/repair_writeup_order.pl, #5071).
use strict;
use warnings;
use FindBin;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5), "$FindBin::Bin/lib";
use Test::More;
use Everything;
use Everything::SecurityLog qw(SECLOG_WRITEUP_REORDER);
use WriteTest;

my $JOB = "$FindBin::Bin/../tools/jobs/repair_writeup_order.pl";
require $JOB;

# a, b, c ... in the usual order; capitals are published since the bug
sub made { my ($usual, $now) = @_; my $n = 0; return main::is_the_bug([map { { id => $_, new => /[A-Z]/ ? 1 : 0, added => $n++ } } split //, $usual], [split //, $now]) }
is(made(@$_[0, 1]), $_->[2], "$_->[1] where $_->[0] is usual: " . ($_->[2] ? 'the bug' : 'not the bug')) foreach
    ['abC', 'Cab', 1], ['abCD', 'DCab', 1], ['aBC', 'CaB', 1], ['abCD', 'CabD', 1], ['AB', 'BA', 1],
    ['abC', 'bCa', 0], ['abC', 'Cba', 0], ['abC', 'aCb', 0], ['abc', 'cab', 0], ['abCD', 'CDab', 0], ['a', 'a', 0], ['abC', 'Ca', 0];
is(main::is_the_bug([{ id => 1, new => 0, added => 5 }, { id => 2, new => 1, added => 3 }], [2, 1]), 0, "nor when the one on top wasn't added last");

my $t = WriteTest->new('wo') or plan skip_all => 'app.psgi unavailable';
my ($DB, $APP) = ($t->DB, $t->APP);
my $author = $t->member();

# An e2node with two old writeups and a new one, in this order
sub e2node {
    my ($name, @order) = @_;
    my $e2node = $t->node($name, 'e2node');
    my @writeup = map { $t->writeup($e2node, $author, publishtime => $_) } '2020-01-01', '2020-01-02', '2026-08-01';
    my $place = 0;
    $DB->sqlUpdate('nodegroup', { orderby => $place++ }, "nodegroup_id=$e2node AND node_id=$writeup[$_]") foreach @order;
    return ($e2node, @writeup);
}
sub order { my ($e2node) = @_; return $APP->node_by_id($e2node)->writeup_order }
sub job {
    my (%env) = @_;
    local %ENV = (%ENV, %env);
    delete local $ENV{PERL5LIB};
    return scalar qx{perl $JOB 2>&1};
}

my ($wrong, @wrong)   = e2node('wrong', 2, 0, 1);
my ($chosen, @chosen) = e2node('chosen', 1, 2, 0);
my ($locked, @locked) = e2node('locked', 2, 0, 1);
$DB->sqlUpdate('e2node', { orderlock_user => $t->editor }, "e2node_id=$locked");

my $said = job();
my $change = "e2node $wrong: @{[ @wrong[2, 0, 1] ]} => @wrong\n";
like($said, qr/\Q$change\E/, 'a dry run lists what it would do');
like($said, qr/e2node $chosen left alone: it isn't what the bug makes/, 'not an order somebody chose');
like($said, qr/e2node $locked left alone: the order is locked/, 'nor a locked one');
is_deeply(order($wrong), [@wrong[2, 0, 1]], 'and does nothing');

# Applying it would put the rest of the dev database in order too, so repair just this one
$APP->node_by_id($wrong)->reorder($APP->node_by_name('root', 'user'), $APP->node_by_id($wrong)->usual_order, 'Put right');
is_deeply(order($wrong), \@wrong, 'put right');
is($t->count('seclog', "seclog_subject=$wrong AND seclog_event=" . SECLOG_WRITEUP_REORDER), 1, 'which is logged');

$APP->node_by_id($wrong)->reorder($APP->node_by_name('genericeditor', 'user'), [@wrong[2, 0, 1]], 'By hand');
like(job(), qr/e2node $wrong left alone: it has been reordered since/, "and if an editor then puts the new one on top, that's their choice");

done_testing();
