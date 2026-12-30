#!/usr/bin/perl -w
#
# The developer nodelet's source map: every page lists the Perl file it comes from, and every
# file it lists is there.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;
use Everything::PureGates;
use Everything::SourceMap;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;

my ( $pages, $react, %none, %missing ) = ( 0, 0 );
for my $type (qw(superdoc superdocnolinks restricted_superdoc oppressor_superdoc fullpage)) {
    my $T = $DB->getType($type) or next;
    for my $id ( @{ $DB->{dbh}->selectcol_arrayref("SELECT node_id FROM node WHERE type_nodetype=$T->{node_id}") } ) {
        my $page = $APP->node_by_id($id);
        my $name = $page->page_name;
        next unless exists Everything::PureGates->registry->{$name} || -e "/var/everything/ecore/Everything/Page/$name.pm";
        $pages++;
        my @files = map { $_->{path} } @{ Everything::SourceMap->of($page)->{components} };
        my @perl  = grep { m{\Aecore/} } @files;
        $react++ if grep { m{\Areact/components/} } @files;
        $none{ $page->title } = 1 unless @perl;
        $missing{ $page->title } = $_ for grep { !-e "/var/everything/$_" } @files;
    }
}
cmp_ok( $pages, '>', 200, 'pages checked' );
cmp_ok( $react, '>', 150, 'and the React document most of them fill' );
is_deeply( \%none,    {}, 'each lists its Perl source' );
is_deeply( \%missing, {}, 'and all of them exist' );

done_testing();
