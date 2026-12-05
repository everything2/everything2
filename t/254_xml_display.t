#!/usr/bin/perl
# The xml view (?displaytype=xml) follows the node's own read rule, as its display view does,
# and a user's xml leaves out the fields their homenode keeps private.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use URI::Escape qw(uri_escape_utf8);
use Everything;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

sub cookie_for {
    my ($u) = @_;
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
}

sub xml_as {
    my ( $user, $id ) = @_;
    my @headers = $user ? ( Cookie => cookie_for($user) ) : ();
    my $res = $test->request( HTTP::Request::Common::GET( "/node/$id?displaytype=xml", @headers ) );
    return ( $res->code, $res->content );
}

my $root  = $DB->getNode( 'root',        'user' );
my $plain = $DB->getNode( 'normaluser1', 'user' );

# A discussion only gods may read, and a private collaboration
my ($gods_debate) = $DB->{dbh}->selectrow_array(
    q{SELECT d.debatecomment_id FROM debatecomment d JOIN node n ON n.node_id = d.debatecomment_id
       WHERE n.type_nodetype = ? AND d.restricted IN (1, 114) ORDER BY 1 LIMIT 1},
    {}, $DB->getType('debate')->{node_id} );
my ($private_collab) = $DB->{dbh}->selectrow_array(
    q{SELECT c.collaboration_id FROM collaboration c WHERE c.public = 0 ORDER BY 1 LIMIT 1} );

SKIP: {
    skip 'no gods-only discussion in dev', 4 unless $gods_debate;
    my $doctext = $DB->getNodeById($gods_debate)->{doctext};

    for my $who ( [ undef, 'a guest' ], [ $plain, 'a member outside the group' ] ) {
        my ( $code, $body ) = xml_as( $who->[0], $gods_debate );
        isnt( $code, 200, "$who->[1] gets no xml for a gods-only discussion" );
        unlike( $body, qr/<doctext/, 'and no text from it' );
    }
}

SKIP: {
    skip 'no gods-only discussion in dev', 2 unless $gods_debate;
    my ( $code, $body ) = xml_as( $root, $gods_debate );
    is( $code, 200, 'a god gets the xml' );
    like( $body, qr/<doctext/, 'with its text' );
}

SKIP: {
    skip 'no private collaboration in dev', 2 unless $private_collab;
    my ( $code, $body ) = xml_as( undef, $private_collab );
    isnt( $code, 200, 'a guest gets no xml for a private collaboration' );
    unlike( $body, qr/<doctext/, 'and no text from it' );
}

subtest 'public nodes are unchanged' => sub {
    my ($writeup) = $DB->{dbh}->selectrow_array(
        'SELECT node_id FROM node WHERE type_nodetype = ? ORDER BY node_id LIMIT 1', {},
        $DB->getType('writeup')->{node_id} );
    my ( $code, $body ) = xml_as( undef, $writeup );
    is( $code, 200, 'a guest gets a writeup as xml' );
    like( $body, qr/<doctext/, 'with its text' );
};

subtest "a user's xml has only what their homenode shows" => sub {
    my ( $code, $body ) = xml_as( undef, $root->{node_id} );
    is( $code, 200, 'a guest gets a user as xml' );
    like( $body, qr/<title/, 'with the public fields' );
    for my $private (qw(realname validemail in_room infected votesleft message_forward_to)) {
        unlike( $body, qr/<$private\b/, "but not $private" );
    }
};

done_testing();
