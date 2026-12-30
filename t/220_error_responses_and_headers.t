#!/usr/bin/perl -w
#
# 1. A request that dies gets a generic 500 outside development (no error text, file paths
#    or line numbers); development keeps the details.
# 2. Apache adds the security headers to everything it serves.
# 3. Pages carry a script policy whose nonce is on every script tag, new on each page.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use Everything;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

# A request that reliably dies, whatever the endpoints themselves put up with.
sub failing_request {
    no warnings 'redefine';
    local *Everything::APIRouter::dispatcher = sub { die "deliberate failure\n" };
    return $test->request( HTTP::Request::Common::POST(
        '/api/sessions/create', 'Content-Type' => 'application/json', Content => q({"username": "x"}) ) );
}

subtest 'outside development: generic body, nothing about the code' => sub {
    local $Everything::CONF->{environment} = 'production';
    my $res = failing_request();
    is( $res->code, 500, 'still a 500' );
    my $json = eval { decode_json( $res->content ) };
    is( $json && $json->{error}, 'Internal server error', 'API body is generic JSON' );
    ok( $json && !exists $json->{detail}, 'no detail field' );
    unlike( $res->content, qr{/var/everything|\.pm line \d+|caught a die}, 'no paths, line numbers or internals' );

    my ( $code, $headers, $body ) = @{ main::error_response( 0, "boom at /var/everything/ecore/X.pm line 9.\n" ) };
    is( $code, 500, 'page error is a 500' );
    unlike( join( '', @$body ), qr{/var/everything|line 9}, 'page body is generic too' );
};

subtest 'development keeps the details' => sub {
    local $Everything::CONF->{environment} = 'development';
    my $json = eval { decode_json( failing_request()->content ) } || {};
    is( $json->{error}, 'Internal server error', 'same error field' );
    ok( length( $json->{detail} // '' ), 'plus the underlying error as detail' );
};

# --- Apache response headers (live, through the dev container's Apache) ---------------
SKIP: {
    eval { require LWP::UserAgent; 1 } or skip 'LWP::UserAgent unavailable', 1;
    my $ua = LWP::UserAgent->new( timeout => 20, max_redirect => 0 );
    my $probe = $ua->get('http://localhost/');
    skip 'Apache not reachable on localhost', 1 unless $probe && $probe->code;

    for my $path ( '/', '/api/sessions', '/react/main.bundle.js', '/no/such/path/at/all' ) {
        my $res = $ua->get("http://localhost$path");
        is( $res->header('X-Frame-Options'), 'DENY', "$path: X-Frame-Options DENY" );
        is( $res->header('Content-Security-Policy'), "frame-ancestors 'none'; object-src 'none'; base-uri 'self'", "$path: enforced policy" );
        is( $res->header('X-Content-Type-Options'), 'nosniff', "$path: nosniff" );
        is( $res->header('Referrer-Policy'), 'strict-origin-when-cross-origin', "$path: Referrer-Policy" );
        like( $res->header('Strict-Transport-Security') // '', qr/^max-age=\d+$/, "$path: HSTS without includeSubDomains" );
    }

    my %seen;
    for my $path ( '/', '/', '/title/Login', '/no/such/path/at/all' ) {
        my $res = $ua->get("http://localhost$path");
        my ($nonce) = ( $res->header('Content-Security-Policy-Report-Only') // '' ) =~ /^script-src 'nonce-([0-9a-f]{32})' 'strict-dynamic' /;
        ok( $nonce, "$path: has a script policy" ) or next;
        ok( !$seen{$nonce}++, '... with a new nonce' );
        my @tags = grep { !m{application/ld\+json} } $res->decoded_content =~ /(<script\b[^>]*>)/g;
        cmp_ok( scalar(@tags), '>=', 3, '... and script tags' );
        is( scalar( grep { !/ nonce="$nonce"/ } @tags ), 0, '... that all carry it' );
    }
    # One in ten, by chance
    my ( $reporting, %answers );
    for ( 1 .. 300 ) {
        my $res = $ua->get('http://localhost/title/Login');
        $answers{ $res->code }++;
        last if $reporting = ( $res->header('Content-Security-Policy-Report-Only') // '' ) =~ m{; report-uri /api/client_errors$};
    }
    ok( $reporting, 'some page loads ask for reports' ) or diag( 'answers: ', explain( \%answers ) );
    cmp_ok( $reporting, '<', 40, '... but most do not' );

    is( $ua->get('http://localhost/api/sessions')->header('Content-Security-Policy-Report-Only'), undef, 'API replies have no script policy' );
}

done_testing();
