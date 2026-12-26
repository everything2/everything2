#!/usr/bin/perl
# When the client router changes page, useDocumentMeta gives the new page the <head> the server
# would have sent. tests/fixtures/page-meta.json holds both for a few pages: meta is what
# /api/pagestate gives (Everything::PageMetadata), head the tags in the page itself
# (Everything::HTMLShell). This checks that the server still produces exactly that;
# react/hooks/useDocumentMeta.test.js checks that meta turns one page's head into another's.
#
# After changing the metadata: PRINT_PAGE_META=1 perl t/441_client_router_meta.t > tests/fixtures/page-meta.json
use strict;
use warnings;
use utf8;
use FindBin;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use Everything;
use Everything::HTMLShell;

initEverything 'everything';

# Just enough of a node for the metadata, so that nothing here depends on the database
{
    package FakeNode;
    our $AUTOLOAD;
    sub new { my ( $class, %data ) = @_; return bless {%data}, $class }
    sub type { return FakeNode->new( title => $_[0]{type} ) }
    sub NODEDATA { return $_[0] }
    sub can { my ( $self, $name ) = @_; return ref $self && exists $self->{$name} ? sub { $self->{$name} } : UNIVERSAL::can( $self, $name ) }
    sub AUTOLOAD { my $self = shift; ( my $name = $AUTOLOAD ) =~ s/.*:://; return $self->{$name} }
    sub DESTROY { return }
}
{
    package FakeRequest;
    sub new { return bless {}, shift }
    sub is_guest { return 1 }
}

my $site   = 'https://' . $Everything::CONF->canonical_web_server;
my $author = FakeNode->new( type => 'user', node_id => 900_001, title => "O'Brien", createtime => '2001-05-06 07:08:09' );
my $e2node = FakeNode->new( type => 'e2node', node_id => 900_002, title => 'Who &amp; "why" <b>?', createtime => '2002-03-04 05:06:07' );
my %pages  = (
    home => { node => FakeNode->new( type => 'fullpage', node_id => $Everything::CONF->default_guest_node, title => 'Guest Front Page', createtime => '2008-01-01 00:00:00' ),
        path => '/', description => 'Everything2 is a community.' },
    e2node  => { node => $e2node, path => '/title/Who+%26amp%3B+%22why%22+%3Cb%3E%3F', description => 'Two writeups on "why" & who' },
    writeup => { node => FakeNode->new( type => 'writeup', node_id => 900_003, title => 'Who &amp; "why" <b>? (idea)', parent => $e2node, author => $author,
            publishtime => '2020-02-03 04:05:06', edittime => '2021-02-03 04:05:06', createtime => '2020-02-03 04:05:06' ),
        path => '/user/O%27Brien/writeups/Who', description => 'Café, 美国 </script>' },
    user => { node => $author, path => '/user/O%27Brien', description => '', index => 'noindex' },
);

my %made;
for my $name ( keys %pages ) {
    my $page  = $pages{$name};
    my $shell = Everything::HTMLShell->new(
        node => $page->{node}, REQUEST => FakeRequest->new, e2_json => '{}', basesheet => '', zensheet => '', printsheet => '',
        react_bundle => '', favicon => '', body_class => '',
        canonical_url => $site . $page->{path}, metadescription => $page->{description}, meta_robots_index => $page->{index} || 'index',
    );
    # The tags that depend on the page; the rest are the same everywhere
    my $head = join '', grep { /\A<(?:title|link rel="canonical"|meta (?:name="(?:robots|description|twitter:)|property=)|script type="application\/ld\+json")/ }
        split /^/, $shell->_render_head;
    $made{$name} = { meta => $shell->page_metadata->as_hashref, head => $head };
}

my $json = JSON->new->utf8->canonical->pretty;
# The structured data is written in no particular order, and its text is already encoded
for my $page ( values %made ) {
    $page->{head} =~ s{(<script type="application/ld\+json">)(.*)(</script>)}{$1 . Everything::HTMLShell::script_safe_json( JSON->new->canonical->ascii->encode( decode_json($2) ) ) . $3}es;
}

if ( $ENV{PRINT_PAGE_META} ) {
    print $json->encode( \%made ) or die $!;
    exit;
}

open my $fh, '<:raw', "$FindBin::Bin/../tests/fixtures/page-meta.json" or die "page-meta.json: $!";
my $fixture = decode_json( do { local $/ = undef; <$fh> } );
close $fh;

# Through JSON and back, so numbers and strings compare as the client sees them
my $now = decode_json( $json->encode( \%made ) );
is_deeply( [ sort keys %$fixture ], [ sort keys %$now ], 'the same pages' );
for my $name ( sort keys %$now ) {
    is_deeply( $fixture->{$name}{meta}, $now->{$name}{meta}, "$name: the metadata" );
    is( $fixture->{$name}{head}, $now->{$name}{head}, "$name: the head" );
}

done_testing();
