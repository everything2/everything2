#!/usr/bin/perl -w
#
# Going into a room and out again, the list of who's in it, and a room's name and topic.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use TestSeed;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;
my $room;
END { if ($DB) { $DB->nukeNode( $room->NODEDATA, -1 ) if $room; TestSeed::cleanup($DB) } }

my $root = $DB->getNode( 'root', 'user' );
$room = $APP->node_by_id( $DB->insertNode( "Room with members $$" . time, 'room', $root, { doctext => '' } ) );
my $id = $room->node_id;

my $person = sub { return $APP->get_blessed_node( TestSeed::make_user( $DB, $APP, label => 'roommember', @_ ) ) };
my $listed = sub { return $DB->sqlSelectHashref( '*', 'room', 'member_user=' . $_[0]->node_id ) || {} };
my $stored = sub { return $DB->sqlSelect( 'in_room', 'user', 'user_id=' . $_[0]->node_id ) };

subtest 'in and out' => sub {
    my $user = $person->( experience => 1234 );
    my $seen = $DB->sqlSelect( 'lasttime', 'user', 'user_id=' . $user->node_id );

    $user->change_room($id);
    is( $user->in_room,   $id, 'they are in the room' );
    is( $stored->($user), $id, '  in the database too' );
    my $row = $listed->($user);
    is_deeply( [ @{$row}{qw(room_id nick experience borgd visible op)} ], [ $id, $user->title, 1234, 0, 0, 0 ], '  and on its list as they are' );

    $user->change_room(0);
    is( $stored->($user),            0, 'outside again' );
    is( $listed->($user)->{room_id}, 0, '  and listed there' );
    is( $DB->sqlSelect( 'COUNT(*)', 'room', 'member_user=' . $user->node_id ), 1, '  once' );
    is( $DB->sqlSelect( 'lasttime', 'user', 'user_id=' . $user->node_id ), $seen, 'when they were last here is as it was' );
};

subtest 'what the list says about them' => sub {
    my $user = $person->();
    Everything::setVars( $user->NODEDATA, { borged => 1, visible => 1 } );
    $user = $APP->node_by_id( $user->node_id );
    $user->list_in_room($id);
    is_deeply( [ @{ $listed->($user) }{qw(borgd visible op)} ], [ 1, 1, 0 ], 'borged and cloaked' );

    my $admin = $APP->node_by_name( 'e2e_admin', 'user' );
    my $was   = $admin->in_room;
    $admin->list_in_room($id);
    is( $DB->sqlSelect( 'op', 'room', "room_id=$id AND member_user=" . $admin->node_id ), 1, 'an admin' );
    $DB->sqlDelete( 'room', "room_id=$id AND member_user=" . $admin->node_id );
    is( $admin->in_room, $was, '  which moves nobody' );
};

subtest 'suspended from changing rooms' => sub {
    my $user = $person->();
    $APP->suspendUser( $user->NODEDATA, 'changeroom', $root, 300 );
    $user->change_room($id);
    is( $stored->($user), 0, 'they stay where they are' );
    $user->change_room( $id, 'force' );
    is( $stored->($user), $id, 'unless somebody moves them' );
    $APP->unsuspendUser( $user->NODEDATA, 'changeroom', $root );
};

subtest 'name and topic' => sub {
    is( Everything::Node::room->name_and_topic(0)->{roomName},   'outside',    'outside' );
    is_deeply( Everything::Node::room->name_and_topic($id), { roomName => $room->title }, 'a room without a topic' );
    ok( !exists Everything::Node::room->name_and_topic(2**31 - 1)->{roomName}, "a room that doesn't exist has no name" );
};

subtest 'when the room goes' => sub {
    my $user = $person->();
    $user->change_room($id);
    is( Everything::Node::room->move_everyone_outside( 0, undef, -1 ), 0, 'nobody is moved for no room' );
    cmp_ok( Everything::Node::room->move_everyone_outside($id), '>=', 1, 'whoever was in it is moved' );
    is( $stored->($user), 0, '  outside' );
    is_deeply( $listed->($user), {}, '  without being listed there' );
};

done_testing();
