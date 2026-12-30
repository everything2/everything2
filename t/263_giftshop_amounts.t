#!/usr/bin/perl
# E2 Gift Shop amounts (buy votes, give votes, buy eggs) and gifts through the real /api/giftshop
# routes: only whole numbers in range go through, gifts go to another member, and whatever is
# refused leaves balances as they were.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $shopper = TestSeed::make_user( $DB, $APP, label => 'gs-shopper', password => 'blah',
    experience => 50000, numwriteups => 100, GP => 1000, votesleft => 20 );
my $friend = TestSeed::make_user( $DB, $APP, label => 'gs-friend', votesleft => 10 );
END { TestSeed::cleanup($DB) if $DB }
ok( $shopper && $friend, 'a high-level shopper and a friend' );

my $row    = $DB->getNodeById( $shopper->{node_id}, 'force' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");

sub shop {
    my ( $route, $body ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        "/api/giftshop/$route", Cookie => $cookie, 'Content-Type' => 'application/json',
        Content => JSON->new->allow_nonref->encode($body) ) );
    return eval { decode_json( $res->content ) } || {};
}

sub user_col { my ( $who, $col ) = @_; ( $DB->sqlSelect( $col, 'user', "user_id=$who->{node_id}" ) // 0 ) + 0 }
sub eggs     { ( Everything::Settings->of( $DB->getNodeById( $shopper->{node_id}, 'force' ) )->{easter_eggs} || 0 ) + 0 }

sub balances {
    return join ',', user_col( $shopper, 'GP' ), user_col( $shopper, 'votesleft' ),
        user_col( $friend, 'votesleft' ), eggs();
}

my @not_amounts = ( 'nan', 'NaN', 'inf', '-1', '2.5', '3abc', ' 3', '', JSON::true, [3], { n => 3 } );

for my $route (qw(buyvotes givevotes buyeggs)) {
    for my $bad (@not_amounts) {
        my $before = balances();
        my $body   = { amount => $bad };
        $body->{recipient} = $friend->{title} if $route eq 'givevotes';
        my $r = shop( $route, $body );
        my $shown = ref $bad ? JSON->new->canonical->allow_nonref->encode($bad) : "'$bad'";
        ok( !$r->{success}, "$route with amount $shown is refused" ) or diag explain $r;
        is( balances(), $before, '  and nothing changes' );
    }
}

# Real purchases and gifts
my $gp = user_col( $shopper, 'GP' );
my $r  = shop( 'buyvotes', { amount => 3 } );
ok( $r->{success}, 'buying 3 votes works' ) or diag explain $r;
is( user_col( $shopper, 'GP' ),        $gp - 3, 'for 3 GP' );
is( user_col( $shopper, 'votesleft' ), 23,      'adding 3 votes' );
is( $r->{message}, 'You purchased 3 votes.', 'and says how many' );

$r = shop( 'givevotes', { recipient => $friend->{title}, amount => 2 } );
ok( $r->{success}, 'giving 2 votes works' ) or diag explain $r;
is( user_col( $shopper, 'votesleft' ), 21, 'taking 2 from the giver' );
is( user_col( $friend,  'votesleft' ), 12, 'and adding 2 for the friend' );

$gp = user_col( $shopper, 'GP' );
$r  = shop( 'buyeggs', {} );
ok( $r->{success}, 'buying an egg with no amount buys one' ) or diag explain $r;
is( eggs(), 1, 'one egg' );
ok( user_col( $shopper, 'GP' ) < $gp, 'paid for in GP' );

$r = shop( 'buyeggs', { amount => 5 } );
ok( $r->{success}, 'buying 5 eggs works' ) or diag explain $r;
is( eggs(), 6, 'six eggs in all' );

# Gifts of votes, C!s and eggs go to another member
sub vars_of { Everything::Settings->of( $DB->getNodeById( $_[0]{node_id}, 'force' ) ) }
sub holdings {
    my ($who) = @_;
    my $v = vars_of($who);
    return join ',', user_col( $who, 'votesleft' ), $v->{cools} || 0, $v->{easter_eggs} || 0, user_col( $who, 'sanctity' );
}
{
    my $giver = $DB->getNodeById( $shopper->{node_id}, 'force' );
    Everything::Settings->save( $giver, { %{ Everything::Settings->of($giver) }, cools => 5 } );
}
is( holdings($shopper), '21,5,6,0', 'the shopper has votes, C!s and eggs to give' );
for my $name ( $shopper->{title}, uc $shopper->{title} ) {
    for my $route (qw(givevotes giveching giveegg)) {
        $r = shop( $route, { recipient => $name, amount => 1 } );
        ok( !$r->{success}, "$route needs another member as the recipient" );
        like( $r->{error}, qr/to yourself/, '  and says so' );
        is( holdings($shopper), '21,5,6,0', '  and nothing changes' );
    }
}
$r = shop( $_, { recipient => $friend->{title}, amount => 1 } ) and ok( $r->{success}, "$_ to a friend works" )
    for qw(givevotes giveching giveegg);
is( holdings($shopper), '20,4,5,0',  'the shopper has one less of each' );
is( holdings($friend),  '13,1,1,3', 'and the friend has one more of each' );

# One of something is "1 vote", "1 egg" (#4867)
$r = shop( 'buyvotes', { amount => 1 } );
is( $r->{message}, 'You purchased 1 vote.', 'buying one vote says "1 vote"' ) or diag explain $r;
$r = shop( 'buyeggs', { amount => 1 } );
is( $r->{message}, 'You purchased 1 easter egg.', 'buying one egg says "1 easter egg"' ) or diag explain $r;
$r = shop( 'givevotes', { recipient => $friend->{title}, amount => 1 } );
like( $r->{message}, qr/^1 vote given to /, 'giving one vote says "1 vote"' ) or diag explain $r;

done_testing();
