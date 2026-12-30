#!/usr/bin/perl
# The client router (react/router/address.js) must read and write page addresses as the server
# does. tests/fixtures/addresses.json says what each address means; this checks that the server's
# own code agrees, and react/router/address.test.js that the JavaScript does.
use strict;
use warnings;
use utf8;
use FindBin;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use Plack::Request;
use Everything;
use Everything::Links;
use Everything::HTML;
use Everything::Request::PlackQuery;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

open my $fh, '<:raw', "$FindBin::Bin/../tests/fixtures/addresses.json" or die "addresses.json: $!";
my $fixture = decode_json( do { local $/ = undef; <$fh> } );
close $fh;

my $root = $DB->getNode( 'root', 'user' );
my @created;

END {
    if ($DB) {
        for my $id ( reverse @created ) {
            my $n = $DB->getNodeById( $id, 'force' );
            $DB->nukeNode( $n, -1, 1, 1 ) if $n;
        }
    }
}

# A request's parameters, as mod_perlInit has them when it looks for the node
sub query_for {
    my ($address) = @_;
    my ( $path, $query ) = split /\?/, $address, 2;
    my $q = Everything::Request::PlackQuery->new( req => Plack::Request->new(
        { REQUEST_METHOD => 'GET', SCRIPT_NAME => $path, PATH_INFO => '', QUERY_STRING => $query // '' } ) );
    local $ENV{REQUEST_URI} = $address;
    Everything::HTML::_recover_route_params_from_request_uri($q);
    return $q;
}

# A name given more than once has a list of values. Nameless ones ("?a&&b") don't matter.
sub values_of {
    my ( $q, $name ) = @_;
    my @values = $q->multi_param($name);
    return @values > 1 ? \@values : $values[0];
}

# The node the page code goes looking for: runs handleUserRequest, stopping where it would search
sub lookup_for {
    my ($q) = @_;
    my $lookup;
    no warnings qw(redefine once uninitialized);
    local *Everything::HTML::nodeName = sub {
        $lookup = { title => $_[0], ( defined $q->param('type') ? ( type => values_of( $q, 'type' ) ) : () ) };
        return;
    };
    local *Everything::HTML::gotoNode = sub {
        my ($id) = @_;
        $lookup = $id eq $Everything::CONF->default_guest_node ? undef : { node_id => $id };
        return;
    };
    local $Everything::HTML::query = $q;
    local $Everything::HTML::USER  = $DB->getNodeById( $Everything::CONF->guest_user );
    Everything::HTML::handleUserRequest();
    return $lookup;
}

sub get { return $test->request( HTTP::Request::Common::GET(shift) ) }

# The node a page shows, or undef if it isn't a page or is only the search results
sub node_shown {
    my ($address) = @_;
    my ($e2) = get($address)->content =~ m{<script id="nodeinfojson"[^>]*>e2 = (.*?)</script>}s;
    my $id = $e2 ? decode_json($e2)->{node_id} : undef;
    return defined $id && $id != $Everything::CONF->search_results ? $id : undef;
}

# The node /api/pagestate gives, or undef if it declines
sub node_from_api {
    my ($address) = @_;
    my $page = decode_json( get($address)->content );
    return $page->{contentData} && $page->{contentData}{type} ? $page->{node_id} : undef;
}

subtest 'addresses' => sub {
    for my $case ( @{ $fixture->{addresses} } ) {
        my $q = query_for( $case->{address} );
        is_deeply( { map { $_ => values_of( $q, $_ ) } grep { length } $q->param }, $case->{params}, "$case->{address} means" );

        # A writeup by its author is looked up here and then, and op=new is refused
        next if defined $q->param('op') || ( $case->{lookup} && $case->{lookup}{author} );
        is_deeply( lookup_for($q), $case->{lookup}, '  and opens' );
    }
};

subtest 'the data for an address is that page\'s' => sub {
    my $opened = 0;
    my %seen;
    for my $case ( grep { $_->{api} && !$seen{ $_->{api} }++ } @{ $fixture->{addresses} } ) {
        my $from_api = node_from_api( $case->{api} );
        next unless defined $from_api;    # the client loads the page instead
        $opened++;
        is( $from_api, node_shown( $case->{address} ), "$case->{api} is $case->{address}" );
    }
    cmp_ok( $opened, '>', 5, 'some of them are real pages' );
};

subtest 'types whose titles are not unique' => sub {
    my @shared = grep { !$DB->getType($_)->{restrictdupes} } map { $DB->getNodeById($_)->{title} } @{ $DB->selectNodeWhere( { type_nodetype => 1 } ) };
    is_deeply( [ sort @shared ], $fixture->{sharedTitleTypes}, 'the list is right' );
};

subtest 'nodes' => sub {
    my %user;
    my $node_id = sub {
        my ( $type, $title, $author, $data ) = @_;
        my $id = $DB->insertNode( $title, $type, $author || $root, $data || {}, 1 );
        push @created, $id if $id;
        return $id;
    };
    for my $case ( @{ $fixture->{nodes} } ) {
        my ( $type, $title, $by ) = @{$case}{qw(type title author)};
        my $author = $by ? $user{$by} ||= $DB->getNode( $by, 'user' ) || $DB->getNodeById( $node_id->( 'user', $by ) ) : undef;
        my %data;
        if ( $type eq 'writeup' ) {
            ( my $parent = $title ) =~ s/ \([^)]*\)\z//;
            my $e2node = $DB->getNode( $parent, 'e2node' );
            $data{parent_e2node} = $e2node ? $e2node->{node_id} : $node_id->( 'e2node', $parent );
        }
        my $there = $DB->getNode( $title, $type, "light" );
        my $id = $there && $DB->getType($type)->{restrictdupes} ? $there->{node_id} : $node_id->( $type, $title, $author, \%data );
        ok( $id, "$type \"$title\"" . ( $by ? " by $by" : '' ) ) or next;

        my ( $address, $api ) = map { defined ? s/\{id\}/$id/r : undef } @{$case}{qw(address api)};
        is( $APP->node_by_id($id)->canonical_url, $address, "  is at $address" );
        is( node_from_api($api), $id, '  and its data at the api\'s address' ) if $api;

        # A draft is only shown to its author
        next if $type eq 'draft';
        my %misses = map { $_ => 1 } @{ $case->{misses} || [] };
        my %path = ( address => $address, link => $case->{link} );
        for my $which (qw(address link)) {
            my $shown = node_shown( $path{$which} ) // 'nothing';
            $misses{$which} ? isnt( $shown, $id, "  $which $path{$which} does not lead to it (a known bug)" )
                            : is( $shown, $id, "  $which $path{$which} leads to it" );
        }
    }
};

done_testing();
