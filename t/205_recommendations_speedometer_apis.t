#!/usr/bin/perl -w
# The recommendation-engines + speedometer tranche (#4539): do_you_c_what_i_c + the_recommender
# collapse into one /api/recommendations (signal=cool|bookmark); noding_speedometer becomes
# /api/noding_speedometer (NoGuest). Each moved its params + query out of a Page (now a pure gate).

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use Everything::API::recommendations;
use Everything::API::noding_speedometer;
use MockRequest;

initEverything('development-docker');
ok($DB, 'DB connection established');

my $root = $DB->getNode('root', 'user');
# Default viewer: a bare mock (user_id 0) so the no-cooluser cases return no_signal
# without depending on whatever cool data a real user happens to have in dev.
my $member = sub { MockRequest->new(is_guest_flag => 0, node_id => 1, title => 'mockmember', query_params => { %{$_[0] || {}} }) };
# A viewer with a REAL NODEDATA, for the case that actually reaches recommendations
# step 3: it calls hasVoted($node, $user->NODEDATA), and getId() on the bare mock's
# empty hashref yields undef -> "voter_user=" -> a SQL syntax error. In prod every
# logged-in user has NODEDATA; only a target that reaches step 3 exercises this.
my $real_viewer = sub { MockRequest->new(is_guest_flag => 0, node_id => $root->{node_id}, nodedata => $root, query_params => { %{$_[0] || {}} }) };
my $guest  = sub { MockRequest->new(is_guest_flag => 1, query_params => { %{$_[0] || {}} }) };

#############################################################################
# recommendations -- signal switching, clamp, error states
#############################################################################
my $rec = Everything::API::recommendations->new;
is_deeply($rec->routes, { '/' => 'list' }, 'recommendations: routes');

# a mock member with no cools/bookmarks -> no_signal, signal echoed
my $c = $rec->list($member->({ signal => 'cool' }));
is($c->[1]{state}, 'no_signal', 'recommendations: no cools -> no_signal');
is($c->[1]{signal}, 'cool', 'recommendations: signal=cool echoed');

my $b = $rec->list($member->({ signal => 'bookmark' }));
is($b->[1]{state}, 'no_signal', 'recommendations: no bookmarks -> no_signal');
is($b->[1]{signal}, 'bookmark', 'recommendations: signal=bookmark echoed');

# an unknown signal falls back to cool
is($rec->list($member->({ signal => 'garbage' }))->[1]{signal}, 'cool',
    'recommendations: unknown signal -> cool');

# maxcools validated (1..100), else default 10
is($rec->list($member->({ maxcools => 50 }))->[1]{maxcools}, 50, 'recommendations: maxcools 50 kept');
is($rec->list($member->({ maxcools => 999 }))->[1]{maxcools}, 10, 'recommendations: maxcools>100 -> 10');
is($rec->list($member->({ maxcools => 'abc' }))->[1]{maxcools}, 10, 'recommendations: non-numeric maxcools -> 10');

# unknown cooluser -> user_not_found
is($rec->list($member->({ cooluser => 'no_such_user_zzz' }))->[1]{state}, 'user_not_found',
    'recommendations: unknown cooluser -> user_not_found');

# a real user with cools runs the full algorithm through step 3 (recommends "swedish
# tomatoë" via the #4539 seed fixture). Uses a real-NODEDATA viewer for hasVoted.
my $real = $rec->list($real_viewer->({ signal => 'cool', cooluser => 'normaluser5', maxcools => 100 }));
if ($real->[1]{success}) {
    ok($real->[1]{num_signal_sampled} > 0, 'recommendations: real cooler sampled some cools');
    ok(ref($real->[1]{recommendations}) eq 'ARRAY', 'recommendations: recommendations is an array');
} else {
    is($real->[1]{state}, 'no_signal', 'recommendations: (dev) normaluser5 has no cools -> no_signal');
}

# Who gets recommended what: two friends who like what the target likes, and what else they cooled
{
    use TestSeed;
    my ($target, $friend, $other, $author) = map { TestSeed::make_user($DB, $APP, label => "rec$_", password => 'blah') } qw(t f o a);
    my @seed = @{ $DB->{dbh}->selectcol_arrayref('SELECT writeup_id FROM writeup JOIN node ON node_id=writeup_id WHERE cooled < 100 ORDER BY writeup_id DESC LIMIT 5') };
    my ($liked, $both, $one, $has, $own) = @seed;
    my $cool = sub { my ($who, @what) = @_; $DB->sqlInsert('coolwriteups', { coolwriteups_id => $_, cooledby_user => $who->{node_id} }) for @what };
    my $was = $DB->sqlSelect('author_user', 'node', "node_id=$own");
    $cool->($target, $liked, $has);
    $cool->($friend, $liked, $both, $has, $own, $one);
    $cool->($other, $liked, $both, $has, $own);
    $DB->sqlUpdate('node', { author_user => $target->{node_id} }, "node_id=$own");
    my $answer = $rec->list($real_viewer->({ signal => 'cool', cooluser => $target->{title}, maxcools => 100 }))->[1];
    $DB->sqlUpdate('node', { author_user => $was }, "node_id=$own");
    $DB->sqlDelete('coolwriteups', "cooledby_user=$_->{node_id}") for $target, $friend, $other;

    my %got = map { $_->{node_id} => $_->{coolcount} } @{ $answer->{recommendations} || [] };
    is($got{$both}, 2, 'recommendations: what both friends cooled, with how many did');
    ok(!$got{$_->[0]}, "recommendations: not $_->[1]") for [ $one, 'what only one did' ], [ $has, 'what the target cooled too' ], [ $own, 'what the target wrote' ];
    TestSeed::cleanup($DB);
}

#############################################################################
# noding_speedometer -- NoGuest, clamp, states, speed calc
#############################################################################
my $spd = Everything::API::noding_speedometer->new;
is($spd->list($guest->())->[1]{state}, 'guest', 'noding_speedometer: guest -> guest state');

# no speedyuser -> form shell (success, no speed)
my $shell = $spd->list($member->());
is($shell->[1]{success}, 1, 'noding_speedometer: no user -> shell success');
ok(!exists $shell->[1]{speed}, 'noding_speedometer: shell has no speed');
is($shell->[1]{username}, 'mockmember', 'noding_speedometer: shell defaults to viewer name');

# unknown user
is($spd->list($member->({ speedyuser => 'no_such_user_zzz' }))->[1]{state}, 'user_not_found',
    'noding_speedometer: unknown user -> user_not_found');

# clocknodes clamps to a positive int
is($spd->list($member->({ speedyuser => 'root', clocknodes => 'abc' }))->[1]{clock_nodes}, 50,
    'noding_speedometer: non-numeric clocknodes -> 50');
is($spd->list($member->({ speedyuser => 'root', clocknodes => -5 }))->[1]{clock_nodes}, 50,
    'noding_speedometer: negative clocknodes -> 50');

# root has plenty of writeups -> full speed calc
my $root = $spd->list($member->({ speedyuser => 'root', clocknodes => 20 }));
SKIP: {
    skip 'root has no writeups in dev', 4 unless $root->[1]{success} && exists $root->[1]{speed};
    like("$root->[1]{speed}", qr/^[\d.]+$/, 'noding_speedometer: speed is numeric');
    ok($root->[1]{total_writeups} > 0, 'noding_speedometer: total_writeups counted');
    ok(exists $root->[1]{level_data}{current_level}, 'noding_speedometer: level_data present');
    unlike(JSON->new->encode($root->[1]), qr/"speed"\s*:\s*"/, 'noding_speedometer: speed serializes as a number (#4108)');
}

done_testing();
