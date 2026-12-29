#!/usr/bin/perl
# The Universal Message JSON Ticker sends room topics, and public rooms' messages to guests (#4761).
#
# The page reads the "room topics" and "public rooms" settings as blessed nodes and passes them to
# getVars. Before getVars learned to read blessed nodes (#4765) both came back empty, so every room's
# topic was blank and guests got no public-room messages. This checks the page itself, as a guest
# and as a member: a public room's topic and recent messages reach a guest, a room that isn't
# public doesn't, and a member gets any room's topic.
#
# Makes a room with a topic and writes a few chatter lines (message rows); removes them at the end.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Encode ();
use Everything;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $topics_node = $DB->getNode( 'room topics',  'setting' );
my $topics  = Everything::getVars($topics_node) || {};
my $public  = Everything::getVars( $DB->getNode( 'public rooms', 'setting' ) ) || {};
my $member  = $DB->getNode( 'normaluser3', 'user' );
my $root    = $DB->getNode( 'root', 'user' );
plan skip_all => 'needs a topic for outside, a public outside, and normaluser3'
  unless length( $topics->{0} // '' ) && $public->{0} && $member;

# A room of our own: no access rule, not public, with a topic
my $stamp  = time() . int( rand 1000 );
my $closed = $DB->insertNode( "ticker room $stamp", 'room', $root, {}, 1 );
plan skip_all => 'could not make a room' unless $closed;
$topics->{$closed} = "ticker topic $stamp";
Everything::setVars( $topics_node, $topics );

my @made;
sub chatter {
    my ( $room, $text ) = @_;
    $DB->sqlInsert( 'message', { msgtext => $text, author_user => $member->{node_id}, for_user => 0, room => $room, -tstamp => 'NOW()' } );
    push @made, $DB->{dbh}->last_insert_id( undef, undef, 'message', 'message_id' );
}
chatter( 0,       "outside line $stamp" );
chatter( $closed, "closed room line $stamp" );

sub ticker {
    my ( $for_node, $as ) = @_;
    my @cookie;
    if ($as) {
        my $u = $DB->getNodeById( $as->{node_id}, 'force' );
        @cookie = ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}") );
    }
    my $res = $test->request( HTTP::Request::Common::GET(
        "/title/Universal%20Message%20JSON%20Ticker?for_node=$for_node&links_noparse=1", @cookie ) );
    my $json = eval { decode_json( $res->content ) } || {};
    return $json->{messages} || {};
}
sub texts { return map { $_->{txt}{content} } @{ $_[0]{msglist}{msg} || [] } }

subtest 'a guest gets outside: its topic and its messages' => sub {
    my $m = ticker(0);
    is( $m->{room}{content}, 'outside', 'the room is outside' );
    is( $m->{topic}{content}, $topics->{0}, "with outside's topic" );
    ok( ( grep { $_ eq "outside line $stamp" } texts($m) ), 'and the line just said there' )
      or diag explain $m;
};

subtest 'the name of who said it, letter for letter' => sub {
    my $speaker = TestSeed::make_user( $DB, $APP, label => 'ticker', title => "Zo\x{e9} \x{141}$stamp" );
    $DB->sqlInsert( 'message', { msgtext => "said by Zoe $stamp", author_user => $speaker->{node_id}, for_user => 0, room => 0, -tstamp => 'NOW()' } );
    push @made, $DB->{dbh}->last_insert_id( undef, undef, 'message', 'message_id' );

    my ($line) = grep { $_->{txt}{content} eq "said by Zoe $stamp" } @{ ticker(0)->{msglist}{msg} || [] };
    is( $line->{from}[0]{content}, $speaker->{title}, 'in the JSON ticker' ) or diag explain $line;

    my $xml = $test->request( HTTP::Request::Common::GET('/title/Universal%20Message%20XML%20Ticker?for_node=0&links_noparse=1') );
    like( Encode::decode( 'UTF-8', $xml->content ), qr/\Q$speaker->{title}\E/, 'and in the XML one' );
};

subtest 'a guest gets nothing from a room that is not public' => sub {
    my $m = ticker($closed);
    ok( !exists $m->{room}, 'no room' );
    ok( !exists $m->{topic}, 'no topic' );
    ok( !( grep { /closed room line \Q$stamp\E/ } texts($m) ), 'and none of its messages' );
};

subtest "a member gets any room's topic" => sub {
    my $m = ticker( $closed, $member );
    is( $m->{room}{room_id}, $closed, 'the room they asked for' );
    is( $m->{topic}{content}, $topics->{$closed}, 'with its topic' );
};

END {
    if ($DB) {
        TestSeed::cleanup($DB);
        $DB->sqlDelete( 'message', 'message_id IN (' . join( ',', map { int } @made ) . ')' ) if @made;
        if ($closed) {
            my $vars = Everything::getVars( $DB->getNode( 'room topics', 'setting' ) ) || {};
            delete $vars->{$closed};
            Everything::setVars( $DB->getNode( 'room topics', 'setting' ), $vars );
            my $room = $DB->getNodeById( $closed, 'force' );
            $DB->nukeNode( $room, -1, 1 ) if $room;
        }
    }
}

done_testing();
