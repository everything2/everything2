#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions ProhibitMagicNumbers ProhibitEscapedCharacters)

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use JSON;

# GET /api/pagestate, against the running container (it's skipped without one).

#############################################################################
# GET /api/pagestate -- the facade endpoint (guest), end-to-end
#############################################################################

SKIP: {
    eval { require LWP::UserAgent; 1 } or skip 'LWP::UserAgent unavailable', 1;
    my $ua   = LWP::UserAgent->new( timeout => 20 );
    my $resp = eval { $ua->get('http://localhost/api/pagestate') };
    skip 'pagestate endpoint unreachable', 1 unless $resp && $resp->is_success;

    is( $resp->code, 200, 'GET /api/pagestate returns 200' );
    like( $resp->header('content-type'), qr{application/json}i, 'JSON content-type' );

    my $page = eval { JSON->new->decode( $resp->content ) };
    ok( ref $page eq 'HASH', 'pagestate decodes to an object' );

    # Full page payload: chrome + the node content + the rendering key.
    ok( exists $page->{user},        'carries chrome identity (user)' );
    ok( exists $page->{newWriteups}, 'carries the newWriteups feed' );
    ok( exists $page->{contentData}, 'carries the node content (contentData)' );
    ok( $page->{contentData} && $page->{contentData}{type},
        'content carries the rendering key (contentData.type)' );

    # Int-key coercion moved client-side (#4381 interim / undo #4383): the server now serves the
    # blob untyped, so node_id arrives as a JSON string and react/utils/normalizeE2 coerces it at
    # ingestion. The normalize_types unit subtest above still pins the (retained) coercion spec.
    like( $resp->content, qr/"node_id":"\d/, 'node_id served untyped (string); client coerces' );

    # Head metadata: the React app sets <title>/canonical/JSON-LD from this on client nav.
    ok( $page->{meta}, 'carries the page head metadata (meta)' );
    ok( $page->{meta} && $page->{meta}{title},     'meta.title present' );
    ok( $page->{meta} && $page->{meta}{canonical}, 'meta.canonical present' );
    ok( $page->{meta} && $page->{meta}{jsonLd} && $page->{meta}{jsonLd}{'@graph'},
        'meta.jsonLd carries a schema.org @graph' );

    # Addressing forms: id, title+type, title-default-e2node, lookup path, bad lookup.
    my $type_of = sub {
        my $r = $ua->get( 'http://localhost' . $_[0] );
        return undef unless $r && $r->is_success;
        my $d = eval { JSON->new->decode( $r->content ) };
        return ( $d->{contentData} || {} )->{type};
    };
    is( $type_of->('/api/pagestate?title=root&type=user'), 'user',
        '?title=root&type=user resolves the user view' );
    is( $type_of->('/api/pagestate/lookup/user/root'), 'user',
        'lookup/:type/:title path form resolves' );

    # Per-document-type addressing: the facade exists to serve controller-class
    # nodes, and each carries the contentData.type that DocumentComponent.js (and
    # the future React router) keys its view off. Superdocs normalize to a
    # document-specific key (title-slug), not the bare "superdoc" type -- pin a
    # few so a normalize/resolve regression can't silently mistype a whole class
    # of pages during the routing flip. Rows whose node isn't in this DB (seed
    # variance) are skipped, not failed.
    my %type_cases = (
        'Settings'                 => [ 'superdoc', 'settings' ],                  # core system superdoc
        "Everything's Most Wanted" => [ 'superdoc', 'everything_s_most_wanted' ],  # content superdoc
        'Coffee Culture'           => [ 'category', 'category' ],                  # category controller-class
    );
    for my $title ( sort keys %type_cases ) {
        my ( $type, $want ) = @{ $type_cases{$title} };
        ( my $esc = $title ) =~ s/([^A-Za-z0-9])/sprintf('%%%02X', ord $1)/ge;
        my $got = $type_of->("/api/pagestate?title=$esc&type=$type");
        if ( !defined $got ) { diag("skip '$title' ($type): not resolvable in this DB"); next; }
        is( $got, $want, "$type '$title' resolves contentData.type='$want'" );
    }

    my $bad = $ua->get('http://localhost/api/pagestate/lookup/e2node/NoSuchNode_zzz_999');
    is( $bad->code, 200, 'bad lookup is still HTTP 200 (E2 convention)' );
    my $bd = JSON->new->decode( $bad->content );
    is( $bd->{success}, 0, 'bad lookup returns success=0' );
}

done_testing();

=head1 NAME

t/142_pagestate_api.t - the /api/pagestate endpoint

=cut
