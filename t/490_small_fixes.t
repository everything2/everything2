#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 490_small_fixes.t
#
# Small things that went wrong on the server, through the real app where there is
# a request to make:
# - asking who's signed in used up the "You gained XP" message (#4174)
# - a writeup's e2node was only named to members (#3390)
# - nobody deletes their own account, or Guest User (#352)
# - titles that are only dots have an address that works (#935)
# - one worker at a time builds the guests' page parts after a deploy (#4493)
# - the chatterbox clean-up says 0 when there's nothing to clean (#3271)
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::DataStash::guestchrome;
use WriteTest;

my $t = WriteTest->new('small') or plan skip_all => 'app.psgi unavailable';
my ($DB, $APP) = ($t->DB, $t->APP);

subtest 'the XP and GP someone gained' => sub {
    my $member = $t->member(GP => 12, experience => 60, vars => { oldexp => 50, oldGP => 10 });
    my $kept = sub { my $vars = $t->vars($member); return "$vars->{oldexp} $vars->{oldGP}" };
    is_deeply([ @{ $t->get($member, '/api/sessions')->{display} }{qw(newxp newgp)} ], [ 10, 2 ], "asking who's signed in says how much") for 1 .. 2;
    is($kept->(), '50 10', 'and leaves it for the page to say');

    my $ticker = $DB->getNode('Personal Session XML Ticker', 'superdoc') || $DB->getNodeById(1262798);
    $t->get($member, "/node/$ticker->{node_id}");
    like($t->route->content, qr/<xpinfo/, 'so does the XML ticker');
    is((split / /, $kept->())[0], 50, 'which leaves it too');

    my $front = $APP->{conf}->default_node;
    is($t->get($member, "/api/pagestate?node_id=$front")->{e2}{epicenter}{experienceGain} // $t->get($member, "/node/$front") && $t->vars($member)->{oldexp}, 60, 'a page says it, and it has been said');
};

subtest "a writeup's e2node" => sub {
    my $member = $t->member();
    my $e2node = $t->node('tea', 'e2node');
    my $id     = $t->writeup($e2node, $member);
    for my $who (undef, $member) {
        my $parent = $t->get($who, "/api/nodes/$id")->{parent} || {};
        is_deeply([ @$parent{qw(node_id writeup_count)} ], [ $e2node, 1 ], ($who ? 'a member' : 'a guest') . ' is told');
    }
};

subtest 'deleting accounts' => sub {
    my $guest_user = $APP->{conf}->guest_user;
    my $root = $t->root;
    my $there = sub { return $t->count('user JOIN node ON node_id=user_id', 'user_id=' . ($_[0] + 0)) };
    # The node is never at risk: nothing here gets as far as deleting it when these fail
    require Everything::API::nodes;
    my $api = Everything::API::nodes->new;
    my $why = sub { my ($id, $by) = @_; return $api->_delete_refused($APP->node_by_id($id), $APP->node_by_id($by)) };
    is($why->($root, $root), 'You cannot delete your own account', 'an admin, their own');
    is($why->($guest_user, $root), 'This node cannot be deleted', 'Guest User');
    my $member = $t->member();
    is($why->($member, $root), undef, "someone else's account can still be deleted by an admin");
    $t->get($member, "/api/nodes/$member/action/delete");
    ok($there->($member), "and a member can't delete theirs");
};

subtest 'titles that are only dots' => sub {
    my $path = sub { my ($title, $type) = @_; return $APP->canonical_path({ node_id => 77, title => $title, type => { title => $type } }) };
    is_deeply([ map { $path->($_, 'e2node') } '.', '..', '...' ], [ '/node/77', '/node/77', '/title/...' ], 'browsers drop a last . or .., so those go by id');
    is($path->('..', 'user'), '/node/77', 'whatever they are');
};

subtest 'one builder at a time' => sub {
    my $stash = Everything::DataStash::guestchrome->new(APP => $APP, CONF => $APP->{conf}, DB => $DB);
    my $was   = $DB->stashData('guestchrome');
    $t->at_end(sub { $DB->stashData('guestchrome', $was) if $was });
    my $builds = 0;
    no warnings 'redefine';    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    local *Everything::DataStash::guestchrome::_build_chrome = sub { $builds++; return { guest => 1 } };

    my $other = $DB->{dbh}->clone;
    is($other->selectrow_array(q{SELECT GET_LOCK('guestchrome', 5)}), 1, 'another worker is building');
    $DB->stashData('guestchrome', { old => {} });
    is($stash->current_or_build, undef, "this one doesn't wait: the page is made in full");
    is($builds, 0, 'and builds nothing');
    $other->do(q{SELECT RELEASE_LOCK('guestchrome')});
    is_deeply($stash->current_or_build, { guest => 1 }, 'when nobody is, it builds');
    is($other->selectrow_array(q{SELECT IS_FREE_LOCK('guestchrome')}), 1, 'and lets go');
    $stash->current_or_build;
    is($builds, 1, 'once');
    $other->disconnect;
};

subtest 'cleaning the chatterbox' => sub {
    $APP->chatterbox_cleanup;
    is($APP->chatterbox_cleanup, '0', 'nothing left to clean');
};

$t->nobody_visited;
done_testing();
