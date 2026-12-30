#!/usr/bin/perl
# An easter egg chat command (/hug someone) uses up one egg when it posts, through the real chatter route.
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

plan skip_all => 'no egg commands setting' unless $DB->getNode( 'egg commands', 'setting' );

my $sender = TestSeed::make_user( $DB, $APP, label => 'eggsender', password => 'blah', online => 1 );
my $target = TestSeed::make_user( $DB, $APP, label => 'eggtarget', GP => 0 );
my $other  = TestSeed::make_user( $DB, $APP, label => 'eggother', GP => 0 );
END { TestSeed::cleanup($DB) if $DB }
ok( $sender && $target && $other, 'a sender and two targets' );

Everything::Settings->save( $sender, { easter_eggs => 2 } );

my $sender_row = $DB->getNodeById( $sender->{node_id}, 'force' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$sender_row->{title}|$sender_row->{passwd}");

sub hug {
    my ($who) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        '/api/chatter/create', Cookie => $cookie, 'Content-Type' => 'application/json',
        Content => encode_json( { message => "/hug $who->{title}" } ) ) );
    return eval { decode_json( $res->content ) } || {};
}
sub eggs_left { ( Everything::Settings->of( $DB->getNodeById( $sender->{node_id}, 'force' ) )->{easter_eggs} || 0 ) + 0 }
sub gp_of { my ($who) = @_; ( $DB->sqlSelect( 'GP', 'user', "user_id=$who->{node_id}" ) || 0 ) + 0 }

is( eggs_left(), 2, 'the sender starts with two eggs' );

my $first = hug($target);
ok( $first->{success}, 'hugging someone works' ) or diag explain $first;
is( gp_of($target), 3, 'and gives them 3 GP' );
is( eggs_left(), 1, 'using up one egg' );

my $again = hug($target);
ok( !$again->{success}, 'saying the same thing again straight away is not posted' );
is( eggs_left(), 1, 'and keeps the egg' );
is( gp_of($target), 3, 'and gives no GP' );

my $second = hug($other);
ok( $second->{success}, 'hugging someone else works' ) or diag explain $second;
is( gp_of($other), 3, 'and gives them 3 GP' );
is( eggs_left(), 0, 'using up the last egg' );

my $third = hug($target);
ok( !$third->{success}, 'with no eggs left, the next hug does not go through' );
like( $third->{error} // '', qr/out of easter eggs/i, 'and says why' );
is( gp_of($target), 3, 'and gives no more GP' );

done_testing();
