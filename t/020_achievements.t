#!/usr/bin/perl -w
#
# Achievements (#4866): the rules in Everything::Achievements, the check that awards them,
# and the places that run it (votes, C!s, usergroups, My Achievements).

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use Everything::Application;
use Everything::Achievements;
use Everything::API::vote;
use Everything::API::cool;
use Everything::API::usergroups;
use Everything::API::achievements;
use TestSeed;

initEverything('development-docker');

{
    package AchRequest;
    sub new { my ( $class, %o ) = @_; return bless {%o}, $class; }
    sub user           { return $_[0]{user}; }
    sub JSON_POSTDATA  { return $_[0]{data} || {}; }
    sub request_method { return $_[0]{method} || 'POST'; }
}

my $ach_id = sub {
    my ($title) = @_;
    return scalar $DB->sqlSelect( 'achievement_id', 'achievement JOIN node ON node_id=achievement_id',
        'title=' . $DB->quote($title) );
};
my $earned = sub {
    my ( $uid, $title ) = @_;
    return scalar $DB->sqlSelect( 'COUNT(*)', 'achieved', "achieved_user=$uid AND achieved_achievement=" . $ach_id->($title) );
};
my $set = sub {
    my ( $uid, %cols ) = @_;
    $DB->sqlUpdate( 'user', \%cols, "user_id=$uid" );
    $DB->getNodeById( $uid, 'force' );
};
my $notification = $DB->getNode( 'achievement', 'notification' );
my $notices = sub {
    my ($uid) = @_;
    return scalar $DB->sqlSelect( 'COUNT(*)', 'notified', "user_id=$uid AND notification_id=$notification->{node_id}" );
};
my $opt_in = sub {
    my ($uid) = @_;
    my $u = $DB->getNodeById( $uid, 'force' );
    my $v = Everything::Settings->of($u);
    $v->{settings} = to_json( { notifications => { $notification->{node_id} => 1 } } );
    Everything::Settings->save( $u, $v );
};

my @made;
my $user = sub {
    my $u = TestSeed::make_user( $DB, $APP, label => shift, experience => 0, GP => 10, votesleft => 50 );
    push @made, $u->{node_id};
    return $u->{node_id};
};

subtest 'every achievement has a rule, and every rule an achievement' => sub {
    my @titles = sort @{ $DB->{dbh}->selectcol_arrayref(
        'SELECT title FROM node JOIN achievement ON achievement_id=node_id') };
    is( scalar @titles, 45, '45 achievements' );
    is_deeply( [ sort keys %{ Everything::Achievements->rules } ], \@titles, 'one rule per achievement title' );

    my $counts = Everything::Achievements->counts;
    for my $title (@titles) {
        my $rule = Everything::Achievements->rules->{$title};
        next unless $rule->{count};
        ok( $counts->{ $rule->{count} }, "$title uses a count that exists ($rule->{count})" );
    }
    ok( Everything::Achievements->rules->{"Fool's Errand"}{never}, "Fool's Errand is retired" );
    is( $DB->sqlSelect( 'achievement_still_available', 'achievement', 'achievement_id=' . $ach_id->("Fool's Errand") ),
        0, '... and no longer listed as available' );
};

subtest "an achievement's name" => sub {
    my %names = (
        experience01000 => 'Are You Experienced?',
        writeupsMonth30 => 'IRON NODER',
        usergroupEdev   => 'Code Monkey',
    );
    for my $title ( sort keys %names ) {
        my $display = $DB->sqlSelect( 'display', 'achievement', 'achievement_id=' . $ach_id->($title) );
        is( Everything::Achievements->name($display), $names{$title}, "$title is called $names{$title}" );
    }
    is( Everything::Achievements->name('Plain [words] here'), 'Plain words here', 'no bold part: the whole display, unlinked' );

    require Everything::Notifications;
    is( Everything::Notifications::achievement( $DB, $APP, { achievement_id => $ach_id->('experience01000') } ),
        'You earned the [My Achievements|Are You Experienced?] achievement!', 'the notification names it and links to My Achievements' );
};

subtest 'every count runs' => sub {
    my $uid = $user->('ach-counts');
    for my $name ( sort keys %{ Everything::Achievements->counts } ) {
        my $value = eval { Everything::Achievements->counts->{$name}->( $APP, $uid ) };
        ok( !$@, "$name runs" ) or diag $@;
    }
};

subtest 'awarding' => sub {
    my $uid = $user->('ach-award');
    $set->( $uid, experience => 999 );
    is_deeply( Everything::Achievements->check( $uid, 'experience' ), [], 'nothing at 999 XP' );

    $set->( $uid, experience => 1000, karma => 20 );
    is_deeply( Everything::Achievements->check( $uid, 'experience' ), [ $ach_id->('experience01000') ],
        '1,000 XP earns the experience achievement' );
    is( $earned->( $uid, 'karma20' ), 0, '... and only that type was checked' );
    is_deeply( Everything::Achievements->check( $uid, 'experience' ), [], 'checking again awards nothing' );
    is( $earned->( $uid, 'experience01000' ), 1, '... and leaves one row' );
    my $age = $DB->sqlSelect( 'TIMESTAMPDIFF(SECOND, achieved_time, UTC_TIMESTAMP())', 'achieved',
        "achieved_user=$uid AND achieved_achievement=" . $ach_id->('experience01000') );
    ok( defined $age && $age >= 0 && $age < 120, '... with the time it was earned (UTC)' );

    $set->( $uid, experience => 10000 );
    is_deeply( Everything::Achievements->check( $uid, 'experience', { dry_run => 1 } ), [ $ach_id->('experience10000') ],
        'a dry run says what would be awarded' );
    is( $earned->( $uid, 'experience10000' ), 0, '... and awards nothing' );

    my %all = map { $_ => 1 } @{ Everything::Achievements->check($uid) };
    ok( $all{ $ach_id->('experience10000') } && $all{ $ach_id->('karma20') }, 'with no types, every type is checked' );
    is( $earned->( $uid, "Fool's Errand" ), 0, "Fool's Errand is never awarded" );

    my $seen = '2026-01-02 03:04:05';
    $set->( $uid, lasttime => $seen, experience => 50000 );
    Everything::Achievements->check($uid);
    is( $earned->( $uid, 'experience50000' ), 1, 'a later check awards more' );
    is( $DB->sqlSelect( 'lasttime', 'user', "user_id=$uid" ), $seen, '... and leaves last seen alone' );
};

subtest 'notifications' => sub {
    my $quiet  = $user->('ach-quiet');
    my $keen   = $user->('ach-keen');
    $opt_in->($keen);
    $set->( $_, experience => 1000 ) for $quiet, $keen;
    Everything::Achievements->check( $_, 'experience' ) for $quiet, $keen;
    is( $notices->($keen), 1, 'a member who turned the notification on is told' );
    is( $notices->($quiet), 0, "a member who didn't isn't" );
    Everything::Achievements->check( $keen, 'experience' );
    is( $notices->($keen), 1, '... and only once' );

    my $silent = $user->('ach-silent');
    $opt_in->($silent);
    $set->( $silent, experience => 1000 );
    Everything::Achievements->check( $silent, 'experience', { notify => 0 } );
    is( $earned->( $silent, 'experience01000' ), 1, 'notify => 0 still awards' );
    is( $notices->($silent), 0, '... without telling them' );
};

subtest 'accounts that never earn' => sub {
    my $guest = $DB->getNode( 'Guest User', 'user' );
    my $before = $DB->sqlSelect( 'COUNT(*)', 'achieved', "achieved_user=$guest->{node_id}" );
    is_deeply( Everything::Achievements->check( $guest->{node_id} ), [], 'Guest User gets nothing' );
    is( $DB->sqlSelect( 'COUNT(*)', 'achieved', "achieved_user=$guest->{node_id}" ), $before, '... and no rows' );
    is_deeply( Everything::Achievements->check( $DB->getNode( 'edev', 'usergroup' )->{node_id} ), [], 'nor does a usergroup' );
    is_deeply( Everything::Achievements->check(0), [], 'nor a missing id' );
};

# Setup only: a writeup with no creation side effects
my $author = $user->('ach-author');
my $title  = "Achievements $$ " . time;
my $e2node = $DB->insertNode( $title, 'e2node', $DB->getNodeById($author), {}, 1 );
my @writeups = map {
    $DB->insertNode( "$title $_", 'writeup', $DB->getNodeById($author), { parent_e2node => $e2node, doctext => 'x' }, 1 )
} 1 .. 2;

subtest 'an upvote checks the author' => sub {
    my $voter = $user->('ach-voter');
    $set->( $author, experience => 999 );
    my $r = Everything::API::vote->new->cast_vote(
        AchRequest->new( user => $APP->node_by_id($voter), data => { weight => 1 } ), $writeups[0] )->[1];
    is( $r->{success}, 1, 'the vote counts' );
    is( $earned->( $author, 'experience01000' ), 1, "the author's 1,000th XP earns the achievement" );
};

subtest 'a C! checks the author' => sub {
    my $cooler = $user->('ach-cooler');
    my $u = $DB->getNodeById( $cooler, 'force' );
    my $v = Everything::Settings->of($u);
    $v->{cools} = 3;
    Everything::Settings->save( $u, $v );
    $set->( $author, experience => 9980 );
    my $r = Everything::API::cool->new->award_cool( AchRequest->new( user => $APP->node_by_id($cooler) ), $writeups[1] )->[1];
    is( $r->{success}, 1, 'the C! counts' ) or diag explain $r;
    is( $earned->( $author, 'experience10000' ), 1, 'the 20 XP that takes the author to 10,000 earns the achievement' );
};

subtest 'joining a usergroup' => sub {
    my $member = $user->('ach-member');
    my $edev   = $APP->node_by_id( $DB->getNode( 'edev', 'usergroup' )->{node_id} );
    my $admin  = $APP->node_by_id( $DB->getNode( 'root', 'user' )->{node_id} );
    Everything::API::usergroups->new->adduser( AchRequest->new( user => $admin, data => [$member] ), $edev->node_id );
    is( $earned->( $member, 'usergroupEdev' ), 1, 'being added to edev earns its achievement' );
    $DB->removeFromNodegroup( $edev->NODEDATA, $DB->getNodeById($member), -1 );
    $edev->cache_refresh;
};

subtest 'My Achievements checks when it opens' => sub {
    my $uid = $user->('ach-page');
    $set->( $uid, experience => 1000 );
    my $api = Everything::API::achievements->new;
    my $me  = $APP->node_by_id($uid);

    my $r = $api->check( AchRequest->new( user => $me ) )->[1];
    is( $r->{success}, 1, 'the check succeeds' );
    is_deeply( $r->{awarded}, [ $ach_id->('experience01000') ], 'it awards what the member missed' );
    ok( ( grep { $_->{id} == $ach_id->('experience01000') } @{ $r->{achieved} } ), '... and lists it as earned' );
    is( $r->{achieved_count}, 1, '... in the count' );
    ok( !( grep { $_->{id} == $ach_id->("Fool's Errand") } @{ $r->{unachieved} } ), 'retired achievements are not listed to earn' );
    is( $r->{total_count}, $r->{achieved_count} + @{ $r->{unachieved} }, 'the total adds up' );

    is( $api->check( AchRequest->new( user => $me, method => 'GET' ) )->[1]{success}, 0, 'only POST checks' );
    is( $api->check( AchRequest->new( user => $APP->node_by_id( $DB->getNode( 'Guest User', 'user' )->{node_id} ) ) )->[1]{success},
        0, 'guests are turned away' );

    $DB->sqlInsert( 'achieved', { achieved_user => $uid, achieved_achievement => $ach_id->('karma20') } );
    is( Everything::Achievements->list( $APP, $uid )->{achieved_count}, 2, 'the list reads earned rows' );
};

$DB->sqlDelete( 'vote', 'vote_id IN (' . join( ',', @writeups ) . ')' );
$DB->sqlDelete( 'coolwriteups', 'coolwriteups_id IN (' . join( ',', @writeups ) . ')' );
for my $id ( @writeups, $e2node ) {
    my $n = $DB->getNodeById( $id, 'force' ) or next;
    $DB->nukeNode( $n, -1, 1, 1 );
}
if (@made) {
    my $ids = join ',', @made;
    $DB->sqlDelete( 'achieved', "achieved_user IN ($ids)" );
    $DB->sqlDelete( 'notified', "user_id IN ($ids)" );
}
TestSeed::cleanup($DB);

done_testing();
