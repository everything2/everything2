#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Saving a member keeps their GP, experience and votes: whatever spends or grants those writes
# them itself, and every other save leaves them as they are in the database.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestRoute;
use TestSeed;

initEverything 'everything';

my $DB  = $Everything::DB;
my $APP = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB; }

my $made = TestSeed::make_user($DB, $APP, label => 'saver', GP => 100, experience => 50, votesleft => 7);
my $id   = int($made->{node_id});
my $row  = sub { return $DB->sqlSelectHashref('GP, experience, votesleft, sanctity, lasttime', 'user', "user_id=$id") };

# What a page holds: a copy of the member that's no longer what the database says
my $older_copy = sub {
    my $user = $DB->getNodeById($id, 'force');
    $DB->sqlUpdate('user', { GP => 100, experience => 50, votesleft => 7 }, "user_id=$id");
    @$user{qw(GP experience votesleft)} = (900, 900, 900);
    return $user;
};

my $user = $older_copy->();
my $vars = Everything::Settings->of($user);
$vars->{t370} = 1;
Everything::Settings->save($user, $vars);
my $now = $row->();
is_deeply([@$now{qw(GP experience votesleft)}], [100, 50, 7], 'saving settings keeps the balances');
is(Everything::Settings->of($DB->getNodeById($id, 'force'))->{t370}, 1, '...and saves the settings');

$user = $older_copy->();
$user->{sanctity} = 3;
$DB->update_node_except_balances($user, -1);
$now = $row->();
is_deeply([@$now{qw(GP experience votesleft sanctity)}], [100, 50, 7, 3], 'so does saving the rest of the row');
is($now->{lasttime}, undef, 'the last sign-in time is untouched');

$user = $DB->getNodeById($id, 'force');
$user->{GP} = 60;
$DB->updateNode($user, -1);
is($row->()->{GP}, 60, 'a purchase still writes GP');

ok($APP->get_blessed_node($DB->getNodeById($id, 'force'))->add_votes(5), 'votes are added');
is($row->()->{votesleft}, 12, '...to what the database has');

# What gives and takes them
my $member = sub { return $APP->get_blessed_node($DB->getNodeById($id, 'force')) };
{
    my $settings = $member->()->VARS;
    $settings->{GPoptout} = 1;
    $member->()->set_vars({ %$settings });
    ok(!$member->()->add_gp(5), "GP isn't given to somebody who has opted out");
    is($row->()->{GP}, 60, '...so they have what they had');
    ok($member->()->add_gp(5, 'regardless'), '...unless it has to be');
    is($row->()->{GP}, 65, '...and then they have it');
    delete $settings->{GPoptout};
    $member->()->set_vars($settings);
    ok($member->()->add_gp(-5), 'and it can be taken from somebody who has not');
    is($row->()->{GP}, 60, '...from what the database has');

    is($member->()->add_cools(2), 2, 'C!s are given');
    is($member->()->add_cools(-1), 1, '...and spent');
    is($member->()->add_cools(-3), 0, '...down to none');
    is($member->()->coolsleft, 0, '...which is saved');
}

# The level their XP and writeups come to
{
    my %needs = map { $_ => $APP->node_by_name("level $_", 'setting')->VARS } qw(experience writeups);
    my $level = sub {
        my ($xp, $writeups) = @_;
        my $like = { %{ $DB->getNodeById($id) }, experience => $xp, level => undef, vars => "numwriteups=$writeups" };
        return $APP->get_blessed_node($like)->level;
    };
    my ($xp, $writeups) = map { $needs{$_}{3} } qw(experience writeups);
    is($level->($xp, $writeups), 3, 'enough of both for level 3');
    cmp_ok($level->($xp - 1, $writeups), '<', 3, '...but not one XP short');
    cmp_ok($level->($xp, $writeups - 1), '<', 3, '...nor one writeup short');
    is($APP->node_by_name('Guest User', 'user')->level, 0, 'a guest has none');
}

# The day's votes are saved when they're refilled
$DB->sqlUpdate('user', { votesleft => 0, experience => 50000 }, "user_id=$id");
$user = $DB->getNodeById($id, 'force');
$user->{lasttime} = '2026-12-01 10:00:00';
$vars = Everything::Settings->of($user);
$vars->{numwriteups} = 100;    # with the experience, enough for a level that has votes
Everything::Settings->save($user, $vars);
$user->{votesleft} = 0;
$APP->get_blessed_node($user)->refill_votes_and_cools;
cmp_ok($user->{votesleft}, '>', 0, 'a new day refills the votes');
is($row->()->{votesleft}, $user->{votesleft}, 'the refill is saved');
is($DB->getNodeById($id)->{votesleft}, $user->{votesleft}, '...and seen by the next read');
is($row->()->{lasttime}, undef, 'the last sign-in time is still untouched');

# ...once a day, whatever kind of request comes first
SKIP: {
    my $route = TestRoute->new($DB) or skip 'app.psgi unavailable', 2;
    my $daily = int(TestSeed::make_user($DB, $APP, label => 'daily', password => 'blah', experience => 50000)->{node_id});
    my $left  = sub { return $DB->sqlSelect('votesleft', 'user', "user_id=$daily") };
    my $stored = $DB->getNodeById($daily, 'force');
    Everything::Settings->save($stored, { %{ Everything::Settings->of($stored) }, numwriteups => 100 });
    $DB->sqlUpdate('user', { votesleft => 0 }, "user_id=$daily");
    $route->_send($daily, HTTP::Request::Common::HEAD('/'));
    cmp_ok($left->(), '>', 0, 'the first request of the day refills the votes');
    $DB->sqlUpdate('user', { votesleft => 1 }, "user_id=$daily");
    $route->_send($daily, HTTP::Request::Common::HEAD('/'));
    $route->_send($daily, HTTP::Request::Common::GET('/'));
    is($left->(), 1, 'and later ones leave them as they are');
}

# A request that stops half way leaves nothing behind
my $dbh = $DB->{dbh};
$dbh->{AutoCommit} = 0;
$DB->sqlUpdate('user', { sanctity => 99 }, "user_id=$id");
$DB->closeTransaction;
ok($dbh->{AutoCommit}, 'the connection is ready for the next request');
is($row->()->{sanctity}, 3, 'and an unfinished change is undone');

done_testing();
