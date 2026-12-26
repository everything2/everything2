#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 402_staff_gifts.t
#
# What the staff hand out (#4953), through the real app: GP, XP and C!s
# (superbless), hugs from both teddy bears, Webster's thanks, easter eggs and
# tokens. For each: who may, who may not, a name that isn't one, and the member's
# GP, XP, votes, karma and vars afterwards. t/318 has the first GP and XP grants.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use WriteTest;

my $t = WriteTest->new('staff') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $member = $t->member(GP => 100);
my @everyone_else = (guest => undef, member => $member, chanop => $t->chanop);
my @start = (GP => 10, experience => 200, votesleft => 5);
my $nobody = "nobody $$";

# Another web server has given them XP and votes since this one last read them
my $changed_elsewhere = sub {
    my ($id) = @_;
    $DB->getNodeById($id);
    $DB->sqlUpdate('user', { experience => 250, votesleft => 6 }, "user_id=$id");
    $DB->getCache->incrementGlobalVersion($DB->getNodeById($id));
    return $t->balances($id);
};
my $results = sub { my ($r) = @_; return [ map { $_->{success} ? 1 : 0 } @{ $r->{results} || [] } ] };

subtest 'GP' => sub {
    my ($friend, $abstainer) = ($t->member(@start), $t->member(@start, vars => { GPoptout => 1 }));
    my @names = map { $t->title($_) } $friend, $abstainer;
    my $had = $changed_elsewhere->($friend);
    my $grant = sub { my ($name, $amount) = @_; return $t->post($t->editor, '/api/superbless/grant_gp', { users => [ { username => $name, amount => $amount } ] }) };

    $t->refused(\@everyone_else, '/api/superbless/grant_gp', { users => [ { username => $names[0], amount => 5 } ] }, { status => 403 });
    is_deeply($results->($grant->($names[0], $_)), [0], "'$_' GP is refused") for '1.5', '1e3', '5 OR 1=1', '';
    is_deeply($results->($grant->($nobody, 5)), [0], 'so is a name nobody has');
    is_deeply($results->($grant->($names[1], 5)), [0], '... and a member who opted out of GP');
    $t->moved($friend, $had, {}, 'nothing moved');

    is_deeply($results->($grant->($names[0], 5)), [1], 'an editor grants GP');
    $t->moved($friend, $had, { GP => 5, karma => 1 }, '... with a point of karma, and nothing else');
    is_deeply($results->($grant->($names[0], -3)), [1], '... and takes some back');
    $t->moved($friend, $had, { GP => 2 }, '... with the karma');
    is($t->balances($abstainer)->{GP}, 10, 'the other member has what they had');
    is($t->logged("$names[0] was superblessed 5 GP%"), 1, 'the grant is logged');
};

subtest 'XP and C!s' => sub {
    my $friend = $t->member(@start, vars => { cools => 2, nick => 'keep' });
    my $name = $t->title($friend);
    my $had = $changed_elsewhere->($friend);
    my $grant = sub { my ($what, $to, $amount) = @_; return $t->post($t->root, "/api/superbless/$what", { users => [ { username => $to, amount => $amount } ] }) };

    $t->refused([ @everyone_else, editor => $t->editor ], "/api/superbless/$_", { users => [ { username => $name, amount => 5 } ] }, { status => 403 }) for qw(grant_xp grant_cools);
    is_deeply($results->($grant->('grant_xp',    $name, 'lots')), [0], 'XP: a number is needed');
    is_deeply($results->($grant->('grant_cools', $name, $_)), [0], "C!s: '$_' is refused") for -1, 0, '2.5';
    is_deeply($results->($grant->($_, $nobody, 5)), [0], "$_: so is a name nobody has") for qw(grant_xp grant_cools);
    $t->moved($friend, $had, {}, 'nothing moved');

    is_deeply($results->($grant->('grant_xp', $name, 30)), [1], 'an admin grants XP');
    $t->moved($friend, $had, { experience => 30, karma => 1 }, '... with a point of karma, and nothing else');
    my $r = $grant->('grant_cools', $name, 3);
    is_deeply($results->($r), [1], 'an admin grants C!s');
    is($r->{results}[0]{new_total}, 5, '... on top of the two they had');
    is_deeply([ @{ $t->vars($friend) }{qw(cools nick)} ], [ 5, 'keep' ], '... which is saved, with their other settings');
    $t->moved($friend, $had, { experience => 30, karma => 2 }, '... and a point of karma');
    is($t->logged("$name was given 3 cools%"), 1, '... and logged');
};

for my $bear ([ 'the teddy bear', '/api/teddybear/hug', 'Giant Teddy Bear', 2, 1 ], [ 'the fiery teddy bear', '/api/superbless/fiery_hug', 'Fiery Teddy Bear', -1, -1 ]) {
    my ($what, $path, $suit, $gp, $karma) = @$bear;
    subtest "a hug from $what" => sub {
        my $friend = $t->member(@start);
        my $name = $t->title($friend);
        my $had = $changed_elsewhere->($friend);
        $t->refused([ @everyone_else, editor => $t->editor ], $path, { users => [ { username => $name } ] }, { status => 403 });
        is_deeply($results->($t->post($t->root, $path, { users => [ { username => $nobody } ] })), [0], "it can't hug nobody");
        $t->moved($friend, $had, {}, 'nothing moved');
        my $r = $t->post($t->root, $path, { users => [ { username => $nobody }, { username => '' }, { username => $name } ] });
        is_deeply($results->($r), [ 0, 1 ], 'an admin hugs a member, past a wrong name and an empty line');
        $t->moved($friend, $had, { GP => $gp, karma => $karma }, "... for $gp GP and $karma karma, and nothing else");
        my $bear_id = $DB->getNode($suit, 'user')->{node_id};
        is($t->count('message', "for_user=0 AND author_user=$bear_id AND msgtext=" . $DB->quote("/me hugs $name")), 1, 'the chatterbox sees it');
        is($t->logged("%hugged $name using the [$suit suit]%"), 1, '... and the log');
    };
}

subtest q(Webster's thanks) => sub {
    my $friend = $t->member(@start);
    my $name = $t->title($friend);
    my $had = $changed_elsewhere->($friend);
    my $bless = sub { my (@to) = @_; return $t->post($t->editor, '/api/websterbless/bless', { blessings => \@to }) };
    $t->refused(\@everyone_else, '/api/websterbless/bless', { blessings => [ { user => $name } ] });
    is($bless->()->{success}, 0, 'someone has to be named');
    is_deeply($results->($bless->({ user => $nobody })), [0], '... who exists');
    $t->moved($friend, $had, {}, 'nothing moved');

    is_deeply($results->($bless->({ user => '  ' }, { user => " $name ", writeup => 'aardvark' })), [1], 'an editor thanks a member');
    $t->moved($friend, $had, { GP => 3, karma => 1 }, '... for 3 GP and a point of karma, and nothing else');
    is($t->messages($friend, '%My servants have attended to any errors.'), 1, 'they hear from Webster');
};

subtest 'easter eggs and tokens' => sub {
    my $friend = $t->member(@start, vars => { easter_eggs => 1, nick => 'keep' });
    my $name = $t->title($friend);
    my $had = $t->balances($friend);
    my @only_admins = (@everyone_else, editor => $t->editor);
    $t->refused(\@only_admins, '/api/easter_eggs/bestow', { users => [ { username => $name } ] }, { status => 403 });
    $t->refused(\@only_admins, '/api/the_tokenator/tokenate', { users => [$name] });
    is($t->post($t->root, '/api/the_tokenator/tokenate', { users => $name })->{success}, 0, 'the Tokenator takes a list');

    is_deeply($results->($t->post($t->root, '/api/easter_eggs/bestow', { users => [ { username => $nobody }, { username => $name } ] })), [ 0, 1 ], 'an admin gives an egg');
    is_deeply($results->($t->post($t->root, '/api/the_tokenator/tokenate', { users => [ $nobody, " $name " ] })), [ 0, 1 ], 'and a token');
    is_deeply([ @{ $t->vars($friend) }{qw(easter_eggs tokens nick)} ], [ 2, 1, 'keep' ], 'both are saved, with their other settings');
    $t->moved($friend, $had, {}, '... and no balance moved');
    is($t->messages($friend, "%$_%"), 1, "they are told about the $_") for 'easter egg', 'token';
};

$t->nobody_visited;
done_testing();
