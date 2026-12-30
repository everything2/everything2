#!/usr/bin/perl -w

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use JSON::PP;
use Everything;
use Everything::Request;
use Everything::PageState;
use Everything::DataStash::guestchrome;

# A guest's page (#4371): what doesn't depend on the page comes from the guestchrome cache, and the rest is
# built. The cached half has lists that change by themselves (staff picks), so it's compared with the cache
# rather than with a new one.

initEverything("development-docker");
my $j = JSON::PP->new->canonical->allow_nonref;

my $guest = $APP->node_by_name( 'Guest User', 'user' );
my $gc = Everything::DataStash::guestchrome->new;

$gc->generate;
my $cache = $gc->current_chrome;
ok( $cache, 'there is one for this build' );

my $writeup = $DB->getNodeById( $DB->sqlSelect( 'writeup_id', 'writeup JOIN node ON node_id = parent_e2node', '1=1 LIMIT 1' ) );
ok( $writeup, 'there is a writeup to look at' );

for my $spec ( [ 'tomato', 'e2node' ], [ $writeup->{title}, 'writeup' ], [ 'Content Editors', 'usergroup' ], [ 'root', 'user' ], [ 'Cool Archive', 'superdoc' ] ) {
    my ( $title, $type ) = @$spec;
    my $node = $APP->node_by_id( $type eq 'writeup' ? $writeup->{node_id} : $DB->getId( $DB->getNode( $title, $type ) ) ) or next;
    my $state = Everything::PageState->new( request => Everything::Request->new( user => $guest, node => $node ), node => $node );
    my $data  = $state->data;

    my %cached = map { $_ => $data->{$_} } keys %$cache;
    is( $j->encode( \%cached ), $j->encode($cache), "$type: what's the same everywhere is from the cache" );
    is_deeply( [ sort keys %{ $state->viewer_data } ], [ sort keys %$cache ], '... which has all of it' );

    my $page = $state->page_data;
    is( $j->encode( { map { $_ => $data->{$_} } keys %$page } ), $j->encode($page), '... and the page adds its own' );
    is( $data->{node_id}, $node->node_id, '... for this node' );
    is( $data->{pageheader}{parentLink}{node_id}, $writeup->{parent_e2node}, '... whose header links to its e2node' ) if $type eq 'writeup';
    ok( $data->{contentData}, '... with its content' ) if $type eq 'superdoc';
}

done_testing();

=head1 NAME

t/166_guest_nodeinfo_hydrate.t - guest chrome hydration from the guestchrome cache (#4371)

=cut
