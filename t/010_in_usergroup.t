#!/usr/bin/perl -w

use strict;
use lib qw(/var/everything/ecore);
use Test::More;
use Everything;

initEverything 'everything';
unless($APP->inDevEnvironment())
{
	plan skip_all => "Not in the development environment";
	exit;
}

my $root = getNode("root","user");
my $cme  = getNode("Cool Man Eddie", "user");

# This file mutates the shared "debuggers" usergroup (add then remove CME). If a
# previous run died mid-way it could leave CME in the group, which would fail the
# "not in group" precondition below and make the file order-dependent under
# `prove -j`. Establish a known-clean slate up front, and guarantee teardown in
# the END block, so the file is idempotent regardless of prior state.
{
    my $dbg = getNode("debuggers", "usergroup");
    $DB->removeFromNodegroup($dbg, $cme, -1) if $dbg;
}
END {
    return unless $DB && $cme;
    my $dbg = getNode("debuggers", "usergroup");
    $DB->removeFromNodegroup($dbg, $cme, -1) if $dbg;
}

# has_role: may they act as one? in_group: are they a member?
my %who = map { $_ => $APP->node_by_name($_, 'user') } ('root', 'genericdev', 'genericeditor', 'genericchanop', 'normaluser1', 'Guest User');
my @roles = qw(admin editor chanop developer clientdev sheriff publisher);
my %has = (
	genericdev => ['developer', 'clientdev'],
	genericeditor => ['editor', 'sheriff'],    # the editors' group is a member of the sheriffs'
	genericchanop => ['chanop'],
	normaluser1 => [],
	'Guest User' => [],
);
foreach my $name (sort keys %has)
{
	is_deeply([ grep { $who{$name}->has_role($_) } @roles ], $has{$name}, "what $name may act as");
}
is_deeply([ grep { $who{root}->has_role($_) } @roles ], \@roles, 'an admin may act as anything');

ok($who{root}->in_group('gods'), 'root is in gods');
ok(!$who{root}->in_group($_), "  but isn't a member of $_") foreach ('edev', 'chanops');
ok($who{genericeditor}->in_group('content editors'), 'a title in another case finds the group');
is($who{root}->is_developer, 0, "is_developer is about membership");
is($who{genericdev}->is_developer, 1, '  which a developer has');
is($who{$_}->is_admin, $_ eq 'root' ? 1 : 0, "is_admin for $_") foreach sort keys %who;
is($who{root}->is_editor + $who{root}->is_chanop, 2, 'is_editor and is_chanop are the role, so an admin is both');

my $edev = getNode('edev', 'usergroup');
foreach my $group ($edev, $APP->node_by_name('edev', 'usergroup'))
{
	my $how = ref $group eq 'HASH' ? 'row' : 'node object';
	ok($who{root}->has_role($group) && $who{genericdev}->has_role($group), "has_role takes a group's $how");
	ok(!$who{normaluser1}->has_role($group) && !$who{'Guest User'}->has_role($group), '  and refuses the others');
	ok(!$who{root}->in_group($group) && $who{genericdev}->in_group($group), "in_group takes a group's $how");
}

ok(!$who{root}->has_role(undef), "a group that isn't there lets no one in");
ok(!$who{root}->in_group($_ // undef), '  and has no members') foreach ('fictitious group', undef);
ok(!eval { $who{root}->has_role('editro'); 1 }, "asking for a role that doesn't exist is an error");
like($@, qr/no role called 'editro'/, '  that names it');

# Joining and leaving show at once
my $debuggers = getNode('debuggers', 'usergroup');
my $eddie = $APP->get_blessed_node($cme);
ok(!$eddie->in_group('debuggers'), 'not in debuggers');
ok($DB->insertIntoNodegroup($debuggers, -1, $cme));
ok($eddie->in_group('debuggers') && $eddie->has_role($debuggers), 'joined');
ok($DB->updateNode($debuggers, -1));
ok($eddie->in_group('debuggers'), 'still there after the group is saved');
ok($DB->removeFromNodegroup($debuggers, $cme, -1));
ok(!$eddie->in_group('debuggers'), 'left');

# What the older methods are handed comes out as the same person
is($APP->_user($_)->title, 'root', 'root from ' . (ref $_ || 'an id')) foreach ($root, $root->{node_id}, $who{root}, { node_id => $root->{node_id} });
ok($APP->_user($_)->is_guest, 'the guest account when it is no one') foreach (undef, -1, 0, $edev);

done_testing();
