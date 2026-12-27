#!/usr/bin/perl -w

# Small answers from the smaller APIs, asked through the real app: the writeups-by-type filter, the
# member's list of people they've hidden, chat rooms, clearing a custom style, and what an editor's or
# admin's action on a member leaves alone.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::API::everything_i_ching;
use TestRoute;
use TestSeed;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
END { TestSeed::cleanup($DB) if $DB }

my $member = TestSeed::make_user($DB, $APP, label => 'member', password => 'blah');
my $other  = TestSeed::make_user($DB, $APP, label => 'other', password => 'blah');
my $editor = $DB->getNode('genericeditor', 'user');
my $root   = $DB->getNode('root', 'user');
my $e2node = $DB->getNode('tomato', 'e2node') || $DB->getNodeById($DB->sqlSelect('MIN(node_id)', 'node', 'type_nodetype=' . $DB->getType('e2node')->{node_id}));

sub number { my ($column, $who) = @_; return $DB->sqlSelect($column, 'user', "user_id=$who->{node_id}"); }

subtest 'writeups by type' => sub {
    my ($type) = $DB->getNodeWhere({ title => 'person' }, 'writeuptype');
    my $r = $route->get(undef, "/api/writeups_by_type?wutype=$type->{node_id}");
    is("$r->{current_type} $r->{current_type_name}", "$type->{node_id} person", 'a type is named');
    for my $id (0, $e2node->{node_id}, 999_999_999) {
        $r = $route->get(undef, "/api/writeups_by_type?wutype=$id");
        is("$r->{current_type} $r->{current_type_name}", '0 All', "$id isn't one, so all are listed");
    }
};

subtest 'hiding people' => sub {
    my $id = $other->{node_id};
    my $r = $route->post($member, '/api/userinteractions/create', { node_id => $id, hide_writeups => 1, block_messages => 1 });
    is("$r->{success} $r->{title}", "1 $other->{title}", 'a member can be hidden');
    my $group = $DB->getNode('gods', 'usergroup');
    ok($route->post($member, '/api/userinteractions/create', { username => 'gods', block_messages => 1 })->{success}, 'so can a usergroup');
    is(join(' ', sort map { $_->{type} } @{ $route->get($member, '/api/userinteractions')->{blocked_users} }), 'user usergroup', 'and both are listed');

    for my $what ([ 'an e2node', $e2node->{node_id} ], [ 'nothing', '-1' ], [ 'a list', [$id] ]) {
        is($route->post($member, '/api/userinteractions/create', { node_id => $what->[1], block_messages => 1 })->{error}, 'User not found', "$what->[0] is not a member");
    }
    is($route->post($member, "/api/userinteractions/$e2node->{node_id}/action/update", { block_messages => 1 })->{error}, 'User not found', 'to update either');
    is($DB->sqlSelect('COUNT(*)', 'messageignore', "messageignore_id=$member->{node_id}"), 2, 'only the two are stored');
    $DB->sqlDelete('messageignore', "messageignore_id=$member->{node_id}");
};

subtest 'chat rooms' => sub {
    is($route->post($member, '/api/chatroom/change_room', { room_id => $_ })->{room_title}, 'outside', "'$_' is outside") for (0, '0');
    is($route->post($member, '/api/chatroom/change_room', { room_id => $_ })->{error}, 'Room not found', "$_ is no room") for ('-1', $e2node->{node_id}, 'attic');
};

subtest 'clearing a custom style' => sub {
    my $style = sub { $APP->getVars($DB->getNodeById($member->{node_id}, 'force'))->{customstyle} };
    ok($route->post($member, '/api/preferences/set', { customstyle => 'body { color: red }' }), 'they have one');
    my $had = $style->();
    ok($had, '  stored');
    is($route->get($member, '/api/customstyle/clear')->{error}, 'POST only', 'looking at the address keeps it');
    is($style->(), $had, '  still there');
    ok($route->post($member, '/api/customstyle/clear', {})->{success}, 'the button clears it');
    ok(!$style->(), '  gone');
};

# The member spends while a copy of them read earlier is being saved
subtest 'an action on a member leaves their balances alone' => sub {
    require Everything::API::websterbless;
    my $api  = Everything::API::websterbless->new;
    my $copy = { %{ $DB->getNodeById($other->{node_id}, 'force') } };
    $DB->sqlUpdate('user', { GP => 777, votesleft => 7, experience => 70 }, "user_id=$other->{node_id}");
    $copy->{$_} = 1 for qw(GP votesleft experience);
    $api->award_karma($copy, 1);
    is(join(' ', map { number($_, $other) } qw(karma GP votesleft experience)), '1 777 7 70', 'a thank-you adds karma and nothing else');
};

subtest 'recalculating XP' => sub {
    $DB->sqlUpdate('user', { GP => 20 }, "user_id=$other->{node_id}");
    my $r = $route->post($root, '/api/xp/recalculate', { confirmed => 1, username => $other->{title} });
    ok($r->{success}, 'an admin does it for a member') or diag explain $r;
    is(number('GP', $other), 20 + $r->{gpBonus}, 'their GP goes up by the bonus');
    is($r->{newGP}, number('GP', $other), '  as the answer says');
    is(number('experience', $other), $r->{newXP}, 'and their XP is the new number');
    is($APP->getVars($DB->getNodeById($other->{node_id}, 'force'))->{hasRecalculated}, 1, 'it is marked as done');
};

done_testing();
