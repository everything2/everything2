#!/usr/bin/perl
# Every XML output (the XML tickers and feeds, the node xml views and the sitemaps) is well formed
# and carries titles, names and message text as text, exactly as stored.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use URI::Escape qw(uri_escape_utf8);
use XML::Parser;
use Everything;
use Everything::XML;
use Everything::Sitemap;

initEverything 'everything';

#
# The generator itself
#
subtest 'Everything::XML::generator' => sub {
    my $XG = Everything::XML::generator();
    is( $XG->a( { t => q{1"2&} }, 'a < b & c &amp; d' ),
        '<a t="1&quot;2&amp;">a &lt; b &amp; c &amp;amp; d</a>', 'text and attribute values are escaped, entities too' );
    is( $XG->r( "\n", $XG->c(1), $XG->c('<') ), "<r>\n<c>1</c><c>&lt;</c></r>", 'elements passed as a list nest' );
    is( $XG->r( $XG->c(1) . '' ), '<r>&lt;c&gt;1&lt;/c&gt;</r>', 'a glued-together string is text' );
    is( Everything::XML::generator(':pretty')->r( Everything::XML::generator(':pretty')->c('&') ),
        "<r>\n  <c>&amp;</c>\n</r>", 'the pretty generator escapes too' );
};

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $viewer = $DB->getNode( 'normaluser18', 'user' );    # writes, is messaged, sits in a room
my $sender = $DB->getNode( 'normaluser19', 'user' );
my $root   = $DB->getNode( 'root', 'user' );
my $thing  = $DB->getNode( 'thing', 'writeuptype' );
plan skip_all => 'missing dev fixtures' unless $viewer && $sender && $root && $thing;

#
# Fixtures whose titles and text hold markup and entities
#
my $stamp   = $$ . time;    # digits: soundex ignores them, so search words always fit
my $TITLE   = qq{Tick <b>bold</b> & "co" &amp; $stamp};
my $ROOM    = qq{Room <b>x</b> & "q" $stamp};
my $MESSAGE = qq{Hello <b>there</b> &nbsp; & &amp; $stamp};
my $DOCTEXT = qq{<p>Body &nbsp; <b>strong</b> & more $stamp</p>};
my $PODCAST = qq{Podcast <b>x</b> & $stamp};
my $LINK    = 'http://example.com/episode.mp3?a=1&b=2';
my ( @nodes, @cleanup );

my $e2node = $DB->insertNode( $TITLE, 'e2node', $root, {}, 1 );
my $writeup = $DB->insertNode( "$TITLE (thing)", 'writeup', $viewer,
    { doctext => $DOCTEXT, parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id}, publishtime => '2026-12-05 12:00:00' }, 1 );
$DB->insertIntoNodegroup( $DB->getNodeById( $e2node, 'force' ), $root, $writeup );
my $room    = $DB->insertNode( $ROOM, 'room', $root, {}, 1 );
my $podcast = $DB->insertNode( $PODCAST, 'podcast', $root, { description => '<p>Notes &amp; more</p>', link => $LINK }, 1 );
push @nodes, grep {$_} $writeup, $e2node, $room, $podcast;
ok( $e2node && $writeup && $room && $podcast, 'planted an e2node, a writeup, a room and a podcast' );

$DB->sqlInsert( 'newwriteup', { node_id => $writeup, notnew => 0 } );
push @cleanup, [ 'newwriteup', "node_id=$writeup" ];
$DB->sqlInsert( 'room', { room_id => $room, member_user => $viewer->{node_id}, nick => $viewer->{title}, visible => 0, experience => 0 } );
push @cleanup, [ 'room', "room_id=$room" ];
# Someone else in the room is part-way through being deleted: their node is there, their user row isn't
my $leaving = $DB->insertNode( "leaving $stamp", 'user', $root, {}, 1 );
$DB->sqlDelete( 'user', "user_id=$leaving" );
$DB->getCache->removeNode( $DB->getNodeById($leaving) );
push @nodes, $leaving;
$DB->sqlInsert( 'room', { room_id => $room, member_user => $leaving, nick => "leaving $stamp", visible => 0, experience => 0 } );
for my $to ( 0, $viewer->{node_id} ) {    # the chatterbox outside, then a private message
    $DB->sqlInsert( 'message', { msgtext => $MESSAGE, author_user => $sender->{node_id}, for_user => $to, room => 0 } );
}
push @cleanup, [ 'message', "author_user=$sender->{node_id} AND msgtext LIKE '%$stamp'" ];
# One from an account that has been deleted since
$DB->sqlInsert( 'message', { msgtext => $MESSAGE, author_user => 999999999, for_user => $viewer->{node_id}, room => 0 } );
push @cleanup, [ 'message', "author_user=999999999 AND msgtext LIKE '%$stamp'" ];

#
# Fetch and parse
#
sub cookie_for {
    my ($user) = @_;
    return $user ? ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$user->{title}|$user->{passwd}") ) : ();
}

# Parses a response body as XML (wrapped, so outputs with several top-level elements parse too).
# Returns whether it parsed, the element names and every text node and attribute value.
sub parse_xml {
    my ($xml) = @_;
    $xml =~ s/^\s*<\?xml[^>]*\?>\s*//;
    my ( @elements, $text ) = ( (), '' );
    my $parser = XML::Parser->new( Handlers => {
        Start => sub { my ( undef, $el, %attr ) = @_; push @elements, $el; $text .= join( "\n", '', values %attr ) . "\n" },
        Char  => sub { $text .= $_[1] },
    } );
    my $ok = eval { $parser->parse("<wrap>$xml</wrap>"); 1 };
    return { ok => $ok, error => $@, elements => \@elements, text => $text };
}

sub fetch {
    my ( $user, $path ) = @_;
    return $test->request( HTTP::Request::Common::GET( $path, cookie_for($user) ) );
}

sub node_path {
    my ($title) = @_;
    my ($n) = grep {$_} map { $DB->getNode( $title, $_ ) } qw(ticker fullpage);
    return unless $n;
    return "/node/$n->{node_id}";
}

# Checks one output: it loads and parses, no planted markup became an element, and each expected value is
# there as text.
sub check_output {
    my ( $name, $user, $path, @expected ) = @_;
    subtest $name => sub {
        plan skip_all => "no such page" unless $path;
        my $response = fetch( $user, $path );
        is( $response->code, 200, 'is there' );
        my $r = parse_xml( $response->content );
        ok( $r->{ok}, 'is well-formed XML' ) or diag $r->{error};
        ok( scalar @{ $r->{elements} } > 1, '... with elements, not just text' );
        ok( !grep( { $_ eq 'b' } @{ $r->{elements} } ), 'no markup from the data became an element' );
        for my $want (@expected) {
            ok( index( $r->{text}, $want ) >= 0, "carries \"$want\" as text" );
        }
    };
}

my $v      = $viewer->{title};
my %ticker = map { $_ => node_path($_) } (
    'Available Rooms XML Ticker', 'chatterbox XML ticker', 'Client Version XML Ticker', 'Cool Archive Atom Feed',
    'Cool Nodes XML Ticker', 'Cool Nodes XML Ticker II', 'E2 XML Search Interface', 'Editor Cools XML Ticker',
    "Everything's Best Users XML Ticker", 'Maintenance Nodes XML Ticker', 'My Votes XML Ticker', 'New Nodes XML Ticker',
    'New Writeups Atom Feed', 'New Writeups XML Ticker', 'Node Heaven XML Ticker', 'other users xml ticker',
    'Other Users XML Ticker II', 'Personal Session XML Ticker', 'Podcast RSS Feed', 'private message XML ticker',
    'Random Nodes XML Ticker', 'Raw VARS XML Ticker', 'rdf search', 'Time Since XML Ticker', 'Universal Message XML Ticker',
    'user information XML', 'User Search XML Ticker', 'User Search XML Ticker II', 'XML Interfaces Ticker',
);
my $q = sub { my ( $title, $query ) = @_; $ticker{$title} ? "$ticker{$title}?$query" : undef };

# Outputs that carry the planted values
check_output( 'E2 XML Search Interface',  undef,   $q->( 'E2 XML Search Interface', "keywords=$stamp" ), $TITLE );
check_output( 'rdf search',               undef,   $q->( 'rdf search', "keywords=$stamp" ), $TITLE );
check_output( 'New Nodes XML Ticker',     $viewer, $ticker{'New Nodes XML Ticker'}, $TITLE, $v );
check_output( 'User Search XML Ticker',   $viewer, $q->( 'User Search XML Ticker', "usersearch=$v" ), "$TITLE (thing)" );
check_output( 'User Search XML Ticker II', $viewer, $q->( 'User Search XML Ticker II', "searchuser=$v" ), "$TITLE (thing)", $TITLE );
check_output( 'Available Rooms XML Ticker', undef, $ticker{'Available Rooms XML Ticker'}, $ROOM );
check_output( 'other users xml ticker',   $viewer, $ticker{'other users xml ticker'}, $ROOM );
check_output( 'Other Users XML Ticker II', $viewer, $ticker{'Other Users XML Ticker II'}, $ROOM );
check_output( 'chatterbox XML ticker',    $viewer, $ticker{'chatterbox XML ticker'}, $MESSAGE, $sender->{title} );
check_output( 'private message XML ticker', $viewer, $ticker{'private message XML ticker'}, $MESSAGE, $sender->{title} );
check_output( 'Universal Message XML Ticker', $viewer, $q->( 'Universal Message XML Ticker', 'for_node=me' ), $stamp );
check_output( 'Podcast RSS Feed',         undef,   $ticker{'Podcast RSS Feed'}, $PODCAST, $LINK );
check_output( 'user information XML',     $viewer, $q->( 'user information XML', "finger_title=$v" ), $v );
check_output( 'user information XML, unknown user', $viewer,
    $q->( 'user information XML', 'finger_title=' . uri_escape_utf8("No <b>such</b> & user $stamp") ), "No <b>such</b> & user $stamp" );
check_output( 'Time Since XML Ticker',    $viewer, $q->( 'Time Since XML Ticker', "user=$v" ), $v );

# The rest: well formed, as a member and as a guest
for my $title ( sort keys %ticker ) {
    for my $who ( [ 'a member', $viewer ], [ 'a guest', undef ] ) {
        check_output( "$title, for $who->[0]", $who->[1], $ticker{$title} );
    }
}

# Node xml views
check_output( 'writeup xml view', $viewer, "/node/$writeup?displaytype=xml", "$TITLE (thing)", $DOCTEXT );
check_output( 'e2node xml view',  $viewer, "/node/$e2node?displaytype=xml", $DOCTEXT );
check_output( 'user xml view',    undef,   "/node/$viewer->{node_id}?displaytype=xml", $v );

# Sitemaps
subtest 'sitemaps' => sub {
    for my $xml ( Everything::Sitemap->xml_for( $e2node, $writeup ), Everything::Sitemap->index(2) ) {
        my $r = parse_xml($xml);
        ok( $r->{ok}, 'is well-formed XML' ) or diag $r->{error};
    }
};

END {
    for my $c (@cleanup) { $DB->sqlDelete(@$c) }
    for my $id (@nodes) {
        my $n = $DB->getNodeById( $id, 'force' );
        $DB->nukeNode( $n, -1, 1, 1 ) if $n;
    }
}

done_testing();
