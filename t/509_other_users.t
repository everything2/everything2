#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

#############################################################################
# 509_other_users.t
#
# Everything::OtherUsers (#5090): who a member is told is here, and what
# they're told of them. Cloaked people, borgs and new accounts are for those
# who may know; nobody sees whom they ignore, except an admin.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

our $chance;
BEGIN { *CORE::GLOBAL::rand = sub (;$) { my $n = $_[0] || 1; return defined $chance ? $chance * $n : CORE::rand($n) } }

use Test::More;
use Everything;
use Everything::OtherUsers;
use TestSeed;

initEverything 'everything';
plan skip_all => 'Not in the development environment' unless $Everything::CONF->is_development;

my $old  = '2001-01-01 00:00:00';
# Online, or the job that drops whoever isn't from the rooms can do it in the middle of this
my %who  = map { $_ => TestSeed::make_user($DB, $APP, label => "ou$_", createtime => $old, online => 1) } qw(viewer plain cloaked borged ignored newcomer away);
my $id   = sub { return $who{$_[0]}{node_id} };
my $room = $DB->insertNode("Other Users $$ " . time(), 'room', $DB->getNode('root', 'user'), {}, 1);

$DB->sqlUpdate('user', { in_room => $room }, 'user_id=' . $id->('away'));
$DB->sqlUpdate('node', { createtime => $old }, 'node_id=' . $id->($_)) for grep { $_ ne 'newcomer' } keys %who;
$DB->sqlUpdate('node', { -createtime => 'NOW() - INTERVAL 2 DAY' }, 'node_id=' . $id->('newcomer'));
$DB->sqlDelete('room', 'member_user=' . $id->($_)) for keys %who;
$DB->sqlInsert('room', { room_id => $_ eq 'away' ? $room : 0, member_user => $id->($_), nick => $_, visible => $_ eq 'cloaked' ? 1 : 0,
    borgd => $_ eq 'borged' ? 1 : 0, experience => 0, op => 0 }) for keys %who;
$DB->sqlInsert('messageignore', { messageignore_id => $id->('viewer'), ignore_node => $id->('ignored') });

END {
    if ($DB) {
        $DB->sqlDelete('room', 'member_user=' . $_->{node_id}) for values %who;
        $DB->sqlDelete('messageignore', 'messageignore_id=' . $who{viewer}{node_id});
        if (my $made = $room && $DB->getNodeById($room, 'force')) { $DB->nukeNode($made, -1, 1, 1) }
        TestSeed::cleanup($DB);
    }
}

# Ours, as $viewer is told of them: name => their entry, with `in` for the room
my $told = sub {
    my ($viewer, %settings) = @_;
    $DB->getNodeById($_->{node_id}, 'force') for values %who;
    my $user = $APP->node_by_id(ref $viewer ? $viewer->{node_id} : $DB->getNode($viewer, 'user')->{node_id});
    $user->VARS->{$_} = $settings{$_} for keys %settings;
    my $data = Everything::OtherUsers->new(viewer => $user)->data;
    my %name = map { $id->($_) => $_ } keys %who;
    my %of;
    for my $in (@{$data->{rooms}}) {
        $of{$name{$_->{userId}}} = { %$_, in => $in->{title} } for grep { $name{$_->{userId}} } @{$in->{users}};
    }
    return wantarray ? (\%of, $data) : \%of;
};
my $flags = sub { return join ' ', sort map { $_->{type} } @{$_[0]{flags}} };

subtest 'what a member is told' => sub {
    my ($of, $data) = $told->($who{viewer});
    is(join(' ', sort keys %$of), 'away borged newcomer plain viewer', 'everyone but the cloaked, and whom they ignore');
    is($of->{viewer}{isCurrentUser}, 1, 'which of them they are');
    is($of->{plain}{isCurrentUser}, 0);
    is($flags->($of->{$_}), '', "nothing about the $_ one") for qw(plain borged newcomer);
    is($of->{away}{in}, $APP->node_by_id($room)->title, 'someone in another room, under its name');
    is_deeply($of->{away}{flags}, [ { type => 'room', roomId => $room, roomTitle => $APP->node_by_id($room)->title } ], '  and marked with it, seen from outside');
    is($data->{rooms}[0]{title}, 'Outside', "the viewer's own room comes first");
    is($data->{currentRoomUserCount}, scalar @{$data->{rooms}[0]{users}}, '  with how many are in it');
    is($data->{availableRooms}[-1]{title}, 'outside', 'they can always go outside');
    is(scalar(grep { $_->{title} eq 'Valhalla' } @{$data->{availableRooms}}), 0, '  and not into Valhalla');
    is($data->{suspension}, undef, 'nothing keeps them here');
};

subtest 'what staff are told' => sub {
    my ($of, $data) = $told->('root');
    is(join(' ', sort keys %$of), 'away borged cloaked ignored newcomer plain viewer', 'an admin: everyone');
    is($flags->($of->{cloaked}), 'invisible', '  who is cloaked');
    is($flags->($of->{borged}), 'borged', '  who is borged');
    is_deeply($of->{newcomer}{flags}, [ { type => 'newuser', days => 2, veryNew => 1 } ], '  and who is new');
    ok(scalar(grep { $_->{title} eq 'Valhalla' } @{$data->{availableRooms}}), '  with Valhalla to go to');

    my $chanop = $told->('genericchanop');
    is($flags->($chanop->{borged}) . ',' . $flags->($chanop->{newcomer}), 'borged,', 'a chanop: borgs, but not who is new');
    is($flags->($told->($who{viewer}, infravision => 1)->{cloaked}), 'invisible', 'and whoever has infravision sees the cloaked');
};

subtest 'what they are up to' => sub {
    local $chance = 0.001;
    ok(!$told->($who{viewer})->{plain}{action}, 'nothing, unless you ask');
    my $of = $told->($who{viewer}, showuseractions => 1);
    is_deeply($of->{plain}{action}, { type => 'action', verb => 'eating', noun => 'a carrot' }, 'they are eating a carrot');
    ok(!$of->{viewer}{action}, 'you are not');
    $chance = 0.5;
    ok(!$told->($who{viewer}, showuseractions => 1)->{plain}{action}, 'and mostly nobody is');
};

subtest 'someone kept where they are' => sub {
    my $viewer = $APP->node_by_id($id->('viewer'));
    my $root = $APP->node_by_name('root', 'user');
    $viewer->suspend('changeroom', $root->node_id);
    is_deeply(($told->($who{viewer}))[1]{suspension}, { type => 'indefinite' }, 'for good');
    $viewer->unsuspend('changeroom');
    $viewer->suspend('changeroom', $root->node_id, 600);
    my $kept = ($told->($who{viewer}))[1]{suspension};
    is($kept->{type}, 'temporary', 'for a while');
    cmp_ok(abs($kept->{seconds_remaining} - 600), '<', 60, '  and for how long');
    $viewer->unsuspend('changeroom');
};

done_testing();
