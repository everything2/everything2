#!/usr/bin/perl
# Short URLs and the XML search interface name a node only to viewers who can read it.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::Links;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $author  = $DB->getNode( 'normaluser16', 'user' );
my $other   = $DB->getNode( 'normaluser1',  'user' );
my $private = $DB->getNode( 'private', 'publication_status' );
my $search  = $DB->getNode( 'E2 XML Search Interface', 'ticker' ) || $DB->getNode( 'E2 XML Search Interface' );
plan skip_all => 'missing dev fixtures' unless $author && $other && $private && $search;

my $word  = $$ . time;    # digits only: one unique search word
my @made;
my $draft = $DB->insertNode( "Private notes $word", 'draft', $author,
    { doctext => '<p>notes</p>', publication_status => $private->{node_id} }, 1 );
my $e2node = $DB->insertNode( "Open notes $word", 'e2node', $author, {}, 1 );
push @made, grep {$_} $draft, $e2node;
ok( $draft && $e2node, 'a private draft and an e2node' );

sub cookie_for {
    my ($user) = @_;
    return $user ? ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$user->{title}|$user->{passwd}") ) : ();
}
sub get_as {
    my ( $user, $path ) = @_;
    return $test->request( HTTP::Request::Common::GET( $path, cookie_for($user) ) );
}

subtest 'short URLs' => sub {
    my $short = sub { ( Everything::Links->short( $_[0] ) =~ m{(/s/[^/]+)$} )[0] };
    my $draft_s = $short->($draft);
    my $where = sub { get_as( $_[0], $draft_s )->header('Location') // '' };

    for my $who ( [ 'a guest', undef ], [ 'another member', $other ] ) {
        unlike( $where->( $who->[1] ), qr/Private(?:%20|\+| )notes/, "$who->[0] is not sent to the draft" );
    }
    like( $where->($author), qr/Private(?:%20|\+| )notes/, 'its author is' );
    like( get_as( undef, $short->($e2node) )->header('Location') // '', qr/Open(?:%20|\+| )notes/,
        'a guest follows a short URL to an e2node' );
};

subtest 'XML search' => sub {
    my $results = sub {
        my ( $user, $type ) = @_;
        return get_as( $user, "/node/$search->{node_id}?keywords=$word" . ( $type ? "&typerestrict=$type" : '' ) )->content;
    };
    for my $who ( [ 'a guest', undef ], [ 'another member', $other ] ) {
        unlike( $results->( $who->[1], 'draft' ), qr/Private notes/, "$who->[0] does not find the draft" );
    }
    like( $results->( $author, 'draft' ), qr/Private notes $word/, 'its author does' );
    like( $results->( undef, undef ), qr/Open notes $word/, 'a guest finds the e2node' );
};

END {
    for my $id (@made) {
        my $n = $DB->getNodeById( $id, 'force' );
        $DB->nukeNode( $n, -1, 1, 1 ) if $n;
    }
}

done_testing();
