#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions RequireExtendedFormatting ValuesAndExpressions ProhibitMagicNumbers ProhibitEscapedCharacters ProhibitNoisyQuotes)

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything::Response;

# Return-based response contract (docs/api-driven-architecture.md). Everything::APIRouter::output
# builds an Everything::Response with from_cgi_parts() and returns it for app.psgi to finalize.
# This pins the PSGI triple that comes out: status, headers, cookies and body.
# CGI-free, no framework init -- Everything::Response only needs Plack + Cookie::Baker.

#############################################################################
# Helpers
#############################################################################

# A flat PSGI header list ([k,v,k,v,...]) -> { lc_key => [values in order] }.
# Content-Length is left out: Plack::Response->finalize derives it from the body, and it
# is checked on its own below.
sub header_multimap {
    my ($flat) = @_;
    my %m;
    for ( my $i = 0; $i < @$flat; $i += 2 ) {
        my $k = lc $flat->[$i];
        next if $k eq 'content-length';
        push @{ $m{$k} }, $flat->[ $i + 1 ];
    }
    return \%m;
}

# finalize() the return-based response for a CGI-style header hash + body.
sub finalize_parts {
    my ( $h, $body ) = @_;
    my $r = Everything::Response->from_cgi_parts( $h, $body )->finalize;
    my $got_body = '';
    if ( ref $r->[2] eq 'ARRAY' ) { $got_body = join '', @{ $r->[2] } }
    return ( $r->[0], header_multimap( $r->[1] ), $got_body, $r->[1] );
}

# The matrix mirrors what Everything::APIRouter::output actually produces: every
# API response is application/json; the optional bits are cookies, the cache-control
# that pairs with a cookie, the dev-only CORS header, and varied status codes.
my @cases = (
    {
        name => 'plain JSON 200 with body',
        h    => { status => 200, type => 'application/json', charset => 'utf-8' },
        status  => 200,
        headers => { 'content-type' => ['application/json; charset=utf-8'] },
        body => '{"display":{"is_guest":1}}',
    },
    {
        name => 'header-only 401 (no body)',
        h    => { status => 401, type => 'application/json', charset => 'utf-8' },
        status  => 401,
        headers => { 'content-type' => ['application/json; charset=utf-8'] },
        body => undef,
    },
    {
        name => 'login response: cookie + no-store cache-control',
        h    => {
            status         => 200,
            type           => 'application/json',
            charset        => 'utf-8',
            cookie         => 'userpass=joe%7Cabc; path=/; SameSite=Lax',
            'Cache-Control' => 'private, no-cache, no-store, must-revalidate',
        },
        status  => 200,
        headers => {
            'content-type' => ['application/json; charset=utf-8'],
            'set-cookie'    => ['userpass=joe%7Cabc; path=/; SameSite=Lax'],
            'cache-control' => ['private, no-cache, no-store, must-revalidate'],
        },
        body => '{"display":{"is_guest":0}}',
    },
    {
        name => 'dev mode: Access-Control-Allow-Origin custom header',
        h    => {
            status                       => 200,
            type                         => 'application/json',
            charset                      => 'utf-8',
            '-Access-Control-Allow-Origin' => '*',
        },
        status  => 200,
        headers => {
            'content-type' => ['application/json; charset=utf-8'],
            'access-control-allow-origin' => ['*'],
        },
        body => '{"ok":1}',
    },
    {
        name => 'multiple Set-Cookie (arrayref)',
        h    => {
            status  => 200,
            type    => 'application/json',
            charset => 'utf-8',
            cookie  => [ 'a=1; path=/', 'b=2; path=/' ],
        },
        status  => 200,
        headers => {
            'content-type' => ['application/json; charset=utf-8'],
            'set-cookie' => [ 'a=1; path=/', 'b=2; path=/' ],
        },
        body => '{"ok":1}',
    },
    {
        name => 'status given as "NNN Reason" reduces to the code',
        h    => { status => '404 Not Found', type => 'application/json', charset => 'utf-8' },
        status  => 404,
        headers => { 'content-type' => ['application/json; charset=utf-8'] },
        body => '{"error":"nope"}',
    },
);

#############################################################################
# What each case comes out as
#############################################################################

for my $c (@cases) {
    subtest $c->{name} => sub {
        my ( $status, $headers, $ret_body, $ret_flat ) = finalize_parts( $c->{h}, $c->{body} );

        is( $status, $c->{status}, "status $c->{status}" );
        is_deeply( $headers, $c->{headers}, 'headers (apart from Content-Length)' );

        # Body passes through byte-for-byte (undef body -> empty).
        is( $ret_body, defined $c->{body} ? $c->{body} : '', 'body is unchanged' );

        # If finalize emitted a Content-Length, it equals the body length.
        for ( my $i = 0; $i < @$ret_flat; $i += 2 ) {
            next unless lc $ret_flat->[$i] eq 'content-length';
            is( $ret_flat->[ $i + 1 ], length($ret_body), 'Content-Length equals body length' );
        }
    };
}

#############################################################################
# Specific contract spot-checks 
#############################################################################

subtest 'cookie produces a Set-Cookie header + pairs with Cache-Control' => sub {
    my ( undef, $h ) = finalize_parts(
        {   status => 200, type => 'application/json', charset => 'utf-8',
            cookie => 'userpass=joe; path=/',
            'Cache-Control' => 'private, no-cache, no-store, must-revalidate',
        },
        '{"ok":1}'
    );
    is_deeply( $h->{'set-cookie'}, ['userpass=joe; path=/'], 'Set-Cookie carries the baked cookie value' );
    is( $h->{'cache-control'}[0], 'private, no-cache, no-store, must-revalidate', 'Cache-Control set' );
};

subtest 'two cookies become two Set-Cookie headers in order' => sub {
    my ( undef, $h ) = finalize_parts(
        { status => 200, type => 'application/json', charset => 'utf-8', cookie => [ 'a=1', 'b=2' ] },
        '{}'
    );
    is_deeply( $h->{'set-cookie'}, [ 'a=1', 'b=2' ], 'both Set-Cookie headers, in order' );
};

subtest 'class vs instance invocation both work' => sub {
    my $a = Everything::Response->from_cgi_parts( { status => 200, type => 'application/json' }, '{}' );
    isa_ok( $a, 'Everything::Response', 'class-method call returns a response' );
    my $b = Everything::Response->new->from_cgi_parts( { status => 200, type => 'application/json' }, '{}' );
    isa_ok( $b, 'Everything::Response', 'instance-method call returns a response' );
    is( $a->finalize->[0], 200, 'finalizes to 200' );
};

subtest 'arrayref header args accepted (not just hashref)' => sub {
    my ( $status, $h ) = finalize_parts(
        [ status => 503, type => 'application/json', charset => 'utf-8' ], '{"maint":1}' );
    is( $status, 503, 'arrayref pairs parsed' );
    like( $h->{'content-type'}[0], qr{application/json}, 'type from arrayref' );
};

done_testing();
