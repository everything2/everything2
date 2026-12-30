#!/usr/bin/perl -w
#
# How each achievement is earned (#4866).
#
# First, each count in Everything::Achievements is checked against a small amount of real
# data. Then every achievement that can still be earned is checked at its threshold: with
# its count one short, the check doesn't award it; at the threshold, it does. The counts are
# held at those values for the second part, since some thresholds (50,000 votes, 500 C!s)
# would take far too much data to reach for real. The usergroup achievements use real
# group membership.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Application;
use Everything::Achievements;
use TestSeed;

initEverything('development-docker');

my $writeup_type = $DB->getType('writeup')->{node_id};
my $ach = sub {
    my ($title) = @_;
    return scalar $DB->sqlSelect( 'achievement_id', 'achievement JOIN node ON node_id=achievement_id', 'title=' . $DB->quote($title) );
};
my $earned = sub {
    my ( $uid, $title ) = @_;
    return scalar $DB->sqlSelect( 'COUNT(*)', 'achieved', "achieved_user=$uid AND achieved_achievement=" . $ach->($title) );
};

my ( @users, @nodes, @fake_cool_ids, @fake_voters );
my $user = sub {
    my $u = TestSeed::make_user( $DB, $APP, label => shift, experience => 0, GP => 0 );
    push @users, $u->{node_id};
    return $u->{node_id};
};

# Fake ids for rows that only need to be counted, far from any real node
my $fake = 1_900_000_000 + ( $$ % 10000 ) * 1000;

subtest 'each count, on real data' => sub {
    my $uid    = $user->('ar-counts');
    my $author = $DB->getNodeById($uid);
    my $title  = "Achievement counts $$ " . time;
    my $e2node = $DB->insertNode( $title, 'e2node', $author, {}, 1 );
    push @nodes, $e2node;
    my @w = map {
        my $id = $DB->insertNode( "$title $_", 'writeup', $author, { parent_e2node => $e2node, doctext => 'x' }, 1 );
        push @nodes, $id;
        $id
    } 1 .. 3;

    # Reputation, C!s, publish months and text on the three writeups
    $DB->sqlUpdate( 'node', { reputation => 12 }, "node_id=$w[0]" );
    $DB->sqlUpdate( 'node', { reputation => -3 }, "node_id=$w[1]" );
    $DB->sqlUpdate( 'node', { reputation => 0 },  "node_id=$w[2]" );
    $DB->sqlUpdate( 'writeup', { cooled => 4, publishtime => '2026-03-05 10:00:00' }, "writeup_id=$w[0]" );
    $DB->sqlUpdate( 'writeup', { cooled => 7, publishtime => '2026-03-20 10:00:00' }, "writeup_id=$w[1]" );
    $DB->sqlUpdate( 'writeup', { cooled => 0, publishtime => '2026-04-01 10:00:00' }, "writeup_id=$w[2]" );
    $DB->sqlUpdate( 'document', { doctext => 'Time to defenestrate the printer.' }, "document_id=$w[0]" );

    # C!s received: two on one writeup, one on another. C!s given: three.
    $DB->sqlInsert( 'coolwriteups', { coolwriteups_id => $w[0], cooledby_user => $fake + $_ } ) for 1 .. 2;
    $DB->sqlInsert( 'coolwriteups', { coolwriteups_id => $w[1], cooledby_user => $fake + 3 } );
    push @fake_cool_ids, $fake + 10 + $_ for 1 .. 3;
    $DB->sqlInsert( 'coolwriteups', { coolwriteups_id => $_, cooledby_user => $uid } ) for @fake_cool_ids;

    # Votes: 30 on the 0-reputation writeup (divisive), 29 on the -3 one; four cast by the member
    push @fake_voters, map { $fake + 100 + $_ } 1 .. 30;
    $DB->sqlInsert( 'vote', { vote_id => $w[2], voter_user => $_, weight => 1 } ) for @fake_voters;
    $DB->sqlInsert( 'vote', { vote_id => $w[1], voter_user => $_, weight => -1 } ) for @fake_voters[ 0 .. 28 ];
    $DB->sqlInsert( 'vote', { vote_id => $fake + 200 + $_, voter_user => $uid, weight => 1 } ) for 1 .. 4;

    $DB->sqlUpdate( 'user', { experience => 1234, karma => 5 }, "user_id=$uid" );
    my $v = Everything::Settings->of( $DB->getNodeById( $uid, 'force' ) );
    @$v{qw(easter_eggs_bought tokens_bought spin_wheel)} = ( 6, 7, 8 );
    Everything::Settings->save( $DB->getNodeById($uid), $v );

    my %expect = (
        writeups                => 3,
        cools_given             => 3,
        cools_received          => 3,
        most_cools_on_a_writeup => 7,
        best_reputation         => 12,
        worst_reputation        => -3,
        total_reputation        => 9,
        divisive_writeups       => 1,
        votes_cast              => 4,
        experience              => 1234,
        karma                   => 5,
        best_month              => 2,
        defenestrations         => 1,
        eggs_bought             => 6,
        tokens_bought           => 7,
        wheel_spins             => 8,
    );
    my $counts = Everything::Achievements->counts;
    is_deeply( [ sort keys %$counts ], [ sort keys %expect ], 'every count is checked here' );
    for my $name ( sort keys %expect ) {
        is( $counts->{$name}->( $APP, $uid ), $expect{$name}, "$name" );
    }

    my $empty = $user->('ar-empty');
    is( ( $counts->{$_}->( $APP, $empty ) // 0 ), 0, "$_ is 0 for a new member" ) for sort keys %expect;
};

# Every count rule at its threshold, through the real check
my %held;
{
    my $counts = Everything::Achievements->counts;
    for my $name ( keys %$counts ) {
        my $real = $counts->{$name};
        $counts->{$name} = sub { my ( $A, $uid ) = @_; return exists $held{$uid}{$name} ? $held{$uid}{$name} : $real->(@_) };
    }
}

my %rules = %{ Everything::Achievements->rules };
my @available = @{ $DB->{dbh}->selectall_arrayref(
    'SELECT title, achievement_type FROM achievement JOIN node ON node_id=achievement_id'
      . ' WHERE achievement_still_available=1 ORDER BY title', { Slice => {} } ) };

subtest 'each achievement at its threshold' => sub {
    for my $a ( grep { $rules{ $_->{title} }{count} } @available ) {
        my ( $title, $type ) = @$a{qw(title achievement_type)};
        my $rule = $rules{$title};
        my $uid  = $user->('ar-rule');
        my ( $short, $enough ) =
          defined $rule->{at_least} ? ( $rule->{at_least} - 1, $rule->{at_least} ) : ( $rule->{at_most} + 1, $rule->{at_most} );

        $held{$uid}{ $rule->{count} } = $short;
        Everything::Achievements->check( $uid, $type );
        is( $earned->( $uid, $title ), 0, "$title: not at $rule->{count} $short" );

        $held{$uid}{ $rule->{count} } = $enough;
        Everything::Achievements->check( $uid, $type );
        is( $earned->( $uid, $title ), 1, "$title: earned at $rule->{count} $enough" );
    }
};

subtest 'the usergroup achievements' => sub {
    my %group = (
        usergroupBritnoders => 'britnoders',
        usergroupEdev       => 'edev',
        usergroupNinjagirls => 'ninjagirls',
        usergroupValhalla   => 'valhalla',
        usergroupGods       => 'gods',
    );
    my $root = $DB->getNode( 'root', 'user' );
    for my $title ( sort keys %group ) {
        my $g = $DB->getNode( $group{$title}, 'usergroup' );
        unless ($g) {    # dev has only some of these groups; make the rest for the test
            push @nodes, $DB->insertNode( $group{$title}, 'usergroup', $root, {}, 1 );
            $g = $DB->getNodeById( $nodes[-1], 'force' );
        }
        my $member = $user->('ar-group');
        my $other  = $user->('ar-nogroup');
        $DB->insertIntoNodegroup( $g, -1, $DB->getNodeById($member) );
        Everything::Achievements->check( $_, 'usergroup' ) for $member, $other;
        is( $earned->( $member, $title ), 1, "$title: a member of $group{$title} earns it" );
        is( $earned->( $other, $title ), 0, "$title: someone who isn't doesn't" );
        $DB->removeFromNodegroup( $g, $DB->getNodeById($member), -1 );
    }
};

subtest 'userNate' => sub {
    my $check = $rules{userNate}{check};
    ok( $check->( $APP->get_blessed_node({ %{ $DB->getNode( 'root', 'user' ) }, node_id => 220 }) ), 'user 220 qualifies' );
    my $uid = $user->('ar-nate');
    Everything::Achievements->check( $uid, 'user' );
    is( $earned->( $uid, 'userNate' ), 0, 'nobody else does' );
};

subtest 'retired achievements' => sub {
    my $uid = $user->('ar-retired');
    $held{$uid}{$_} = 1_000_000 for keys %{ Everything::Achievements->counts };
    $held{$uid}{experience} = -5;    # experience-1 asked for negative XP
    Everything::Achievements->check($uid);
    for my $title ( "Fool's Errand", 'writeupsMonthMost', 'writeupsNuked100', 'experience-1' ) {
        is( $earned->( $uid, $title ), 0, "$title is never awarded" );
    }
};

is( scalar( grep { $rules{ $_->{title} }{count} || $rules{ $_->{title} }{check} } @available ), scalar @available,
    'every available achievement was covered above' );

$DB->sqlDelete( 'coolwriteups', 'coolwriteups_id IN (' . join( ',', @fake_cool_ids ) . ')' ) if @fake_cool_ids;
$DB->sqlDelete( 'vote', 'voter_user IN (' . join( ',', @fake_voters ) . ')' ) if @fake_voters;
my @ids = ( @users, @nodes );
$DB->sqlDelete( 'coolwriteups', 'coolwriteups_id IN (' . join( ',', @nodes ) . ')' ) if @nodes;
$DB->sqlDelete( 'vote', 'vote_id IN (' . join( ',', @nodes ) . ") OR voter_user IN (" . join( ',', @users ) . ')' ) if @nodes;
for my $id ( reverse @nodes ) {
    my $n = $DB->getNodeById( $id, 'force' ) or next;
    $DB->nukeNode( $n, -1, 1, 1 );
}
$DB->sqlDelete( 'achieved', 'achieved_user IN (' . join( ',', @users ) . ')' ) if @users;
$DB->sqlDelete( 'notified', 'user_id IN (' . join( ',', @users ) . ')' ) if @users;
TestSeed::cleanup($DB);

done_testing();
