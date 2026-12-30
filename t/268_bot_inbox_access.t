#!/usr/bin/perl
# Shared bot inboxes: an admin works the bot accounts listed in the "bot inboxes" setting
# (reading their mail, sending as them), and every other member's inbox stays their own.
# Through the real /api/messages routes. Users and messages here are planted.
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

my $gods    = $DB->getNode( 'gods', 'usergroup' );
my $setting = $DB->getNode( 'bot inboxes', 'setting' );
plan skip_all => 'no gods group or bot inboxes setting' unless $gods && $setting;

my $bot_config = Everything::Settings->of($setting) || {};
my ($bot) = grep { $_ && $_->{title} ne 'Guest User' }
    map { $DB->getNode( $_, 'user' ) } sort keys %$bot_config;
plan skip_all => 'no configured bot account' unless $bot;

my $token  = "bot-inbox-check-$$-" . time;
my $admin  = TestSeed::make_user( $DB, $APP, label => 'bi-admin',  password => 'blah' );
my $member = TestSeed::make_user( $DB, $APP, label => 'bi-member', password => 'blah' );
ok( $admin && $member, 'an admin and a member' );
$DB->insertIntoNodegroup( $gods, -1, $admin );
END {
    if ($DB) {
        $DB->removeFromNodegroup( $DB->getNode( 'gods', 'usergroup' ), $admin, -1 ) if $admin;
        $DB->sqlDelete( 'message_outbox', 'msgtext LIKE ' . $DB->quote("%$token%") ) if $token;
        TestSeed::cleanup($DB);
    }
}
ok( $APP->get_blessed_node($DB->getNodeById( $admin->{node_id}, 'force' ))->is_admin, 'the admin is in gods' );

$DB->sqlInsert( 'message', {
    for_user    => $member->{node_id},
    author_user => $member->{node_id},
    msgtext     => "note to self $token",
    archive     => 0,
    '-tstamp'   => 'NOW()',
} );
my ($message_id) = $DB->sqlSelect( 'message_id', 'message',
    "for_user=$member->{node_id} AND msgtext=" . $DB->quote("note to self $token") );
ok( $message_id, "a message in the member's inbox" );

sub cookie_for {
    my ($user) = @_;
    my $row = $DB->getNodeById( $user->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
}

sub api {
    my ( $method, $path, $body ) = @_;
    my @headers = ( Cookie => cookie_for($admin) );
    my $req = $method eq 'POST'
        ? HTTP::Request::Common::POST( $path, @headers, 'Content-Type' => 'application/json',
            Content => encode_json($body) )
        : HTTP::Request::Common::GET( $path, @headers );
    my $res = $test->request($req);
    return ( $res, $res->decoded_content // '' );
}

sub sent_by {
    my ($from) = @_;
    return $DB->sqlSelect( 'COUNT(*)', 'message',
        "author_user=$from->{node_id} AND for_user=$member->{node_id} AND msgtext LIKE "
        . $DB->quote("%$token%") ) || 0;
}

# A configured bot inbox
my ( $res, $body ) = api( GET => "/api/messages/?for_user=$bot->{node_id}" );
is( $res->code, 200, "the admin reads $bot->{title}'s inbox" );

( $res, $body ) = api( POST => '/api/messages/create',
    { for_id => $member->{node_id}, send_as => $bot->{node_id}, message => "from the bot $token" } );
is( $res->code, 200, "the admin sends as $bot->{title}" );
is( sent_by($bot), 1, '  and the member gets it from the bot' );

# Another member's own inbox
( $res, $body ) = api( GET => "/api/messages/?for_user=$member->{node_id}" );
isnt( $res->code, 200, "the member's inbox is not listed for the admin" );
unlike( $body, qr/note to self/, '  and none of its messages come back' );

( $res, $body ) = api( GET => "/api/messages/count?for_user=$member->{node_id}" );
isnt( $res->code, 200, "the member's inbox is not counted for the admin" );

( $res, $body ) = api( GET => "/api/messages/$message_id" );
unlike( $body, qr/note to self/, "the member's message is not opened for the admin" );

( $res, $body ) = api( POST => "/api/messages/$message_id/action/archive", {} );
my ($archived) = $DB->sqlSelect( 'archive', 'message', "message_id=$message_id" );
is( $archived, 0, "the member's message stays where they left it" );

my $other = TestSeed::make_user( $DB, $APP, label => 'bi-other' );
( $res, $body ) = api( POST => '/api/messages/create',
    { for_id => $member->{node_id}, send_as => $other->{node_id}, message => "as another member $token" } );
is( sent_by($other), 0, 'the admin sends only as themselves or a bot account' );

done_testing();
