#!/usr/bin/perl -w

use strict;
use lib qw(/var/everything/ecore);
use Test::More tests => 12;
use diagnostics;
use Everything;

initEverything 'everything';
unless($Everything::CONF->is_development)
{
	plan skip_all => "Not in the development environment";
	exit;
}

my $user = getNode("Cool Man Eddie","user");
ok(exists($user->{node_id}), "Got the user okay");
ok($APP->get_blessed_node($user)->can_cloak == 0, "Can't cloak by default");

ok($APP->node_by_id($user->{node_id})->set_parameter('cancloak', 1), "Set cancloak in node params");
ok($APP->get_blessed_node($user)->can_cloak == 1, "Can cloak now due to node params");
ok($APP->node_by_id($user->{node_id})->remove_parameter('cancloak'), "Remove the node parameter");
ok($APP->get_blessed_node($user)->can_cloak == 0, "Can't cloak after parameter removed");

ok($APP->node_by_id($user->{node_id})->set_parameter('level_override', 30) == 1, "Set the user's level to be high enough to cloak");
ok($APP->get_blessed_node($user)->can_cloak == 1, "User can cloak due to high level-ness");
ok($APP->get_blessed_node($user)->level == 30, "Test the level override function while we are here");
ok($APP->node_by_id($user->{node_id})->remove_parameter('level_override') == 1, "Delete the level override");
ok($APP->get_blessed_node($user)->can_cloak == 0, "User can no longer cloak");

ok($APP->node_by_name('root', 'user')->can_cloak == 1, "An admin can cloak");

