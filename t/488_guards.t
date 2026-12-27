#!/usr/bin/perl -w

# Everything::Guard: what has to be true before an API handler runs (#4463).

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::Guard ();
use Everything::API;
use Everything::PureGatePage;

{ package Who; sub new { my ($class, %is) = @_; return bless {%is}, $class } sub is_admin { return shift->{admin} } sub is_editor { return shift->{editor} } sub is_developer { return shift->{developer} } sub is_guest { return shift->{guest} } }
{ package Asked; sub new { my ($class, %is) = @_; return bless { user => Who->new(%is) }, $class } sub user { return shift->{user} } sub is_guest { return shift->user->is_guest } }

{
    package Gifts;
    use Everything::Guard;
    use Everything::HTTP;
    sub new { return bless { ran => [] }, shift }
    sub give { my ($self, $REQUEST, $to) = @_; push @{ $self->{ran} }, "give $to"; return [200, "gave $to"] }
    sub hide { return [200, 'hid'] }
    sub vars { return [200, 'vars'] }
    sub take { my ($self, $gift) = @_; return [200, "took $gift"] }
    sub peek { return [200, 'peeked'] }
    sub _may_take { my ($handler, $self, $REQUEST, $id) = @_; return $id ? $self->$handler("gift $id") : [200, 'no gift'] }
    guard NoGuest    => qw(give hide vars);
    guard StaffOnly    => qw(hide);
    guard DeveloperOnly => qw(vars);
    guard \&_may_take => qw(take);
}
{ package MoreGifts; use parent -norequire, 'Gifts'; use Everything::Guard; guard StaffOnly => qw(peek); sub vars { my $self = shift; return $self->SUPER::vars(@_) } }

my %person = (guest => { guest => 1 }, member => {}, editor => { editor => 1 }, developer => { developer => 1 }, admin => { admin => 1 });
my $said = sub { my ($class, $handler, $who, @args) = @_; my $answer = $class->new->$handler(Asked->new(%{ $person{$who} }), @args); return $answer->[1] || $answer->[0] };

is_deeply({ map { $_ => $said->('Gifts', 'give', $_, 'ann') } keys %person },
    { guest => 401, map { $_ => 'gave ann' } qw(member editor developer admin) }, 'NoGuest');
is_deeply({ map { $_ => $said->('Gifts', 'hide', $_) } keys %person },
    { guest => 401, member => 401, developer => 401, editor => 'hid', admin => 'hid' }, 'StaffOnly');
is_deeply({ map { $_ => $said->('Gifts', 'vars', $_) } keys %person },
    { guest => 401, member => 401, editor => 401, developer => 'vars', admin => 'vars' }, 'DeveloperOnly');
is($said->('Gifts', 'peek', 'guest'), 'peeked', 'nothing else is guarded');
is($said->('Gifts', 'take', 'guest', 7), 'took gift 7', "the class's own guard passes on what it loaded");
is($said->('Gifts', 'take', 'guest', 0), 'no gift', '  or refuses');

is($said->('MoreGifts', 'give', 'guest', 'ann'), 401, 'a subclass inherits them');
is($said->('MoreGifts', 'vars', 'member'), 401, '  also through SUPER');
is($said->('MoreGifts', 'peek', 'member'), 401, '  and can guard what it inherits');
is($said->('Gifts', 'peek', 'member'), 'peeked', '  without changing its parent');
is_deeply(Everything::Guard::guards_on('MoreGifts'),
    { give => ['NoGuest'], hide => [qw(NoGuest StaffOnly)], vars => [qw(NoGuest DeveloperOnly)], take => ['_may_take'], peek => ['StaffOnly'] },
    'guards_on lists them');

ok(!eval { package Gifts; Everything::Guard::guard('NoGusts' => 'give'); 1 }, "a guard that doesn't exist stops the class from loading");
ok(!eval { package Gifts; Everything::Guard::guard('NoGuest' => 'gvie'); 1 }, "  and so does a handler that doesn't");

# Pages and APIs share the permissions: a page's role lets in who the permission of that name does
foreach my $role (qw(Permissive NoGuest StaffOnly StaffOrDeveloper Nobody)) {
    my $page = "Everything::PureGatePage::$role"->new(content => {});
    is_deeply({ map { $_ => $page->check_permission(Asked->new(%{ $person{$_} }))->allowed ? 1 : 0 } keys %person },
        { map { $_ => Everything::Security::lets_in($role, Who->new(%{ $person{$_} })) } keys %person }, "$role on a page");
}

# Every spending endpoint takes them one at a time
initEverything 'everything';
my %SPENDS = (
    bounties => [qw(_create_bounty remove_bounty)], chatter => ['create'], cool => ['award_cool'], costumes => ['buy_costume'],
    e2_penny_jar => [qw(give_penny take_penny)], sanctify => ['give'], vote => ['cast_vote'], wheel => ['spin'], xp => ['recalculate'],
    giftshop => [qw(give_star buy_votes give_votes give_ching buy_ching buy_token set_topic buy_eggs give_egg)],
);
foreach my $api (sort keys %SPENDS) {
    my $class = "Everything::API::$api";
    eval "require $class; 1" or die $@;    ## no critic (ProhibitStringyEval)
    my $on = Everything::Guard::guards_on($class);
    is_deeply([ sort grep { grep { $_ eq 'one_at_a_time' } @{ $on->{$_} } } keys %$on ], [ sort @{ $SPENDS{$api} } ], "$api: one spend at a time");
}

done_testing;
