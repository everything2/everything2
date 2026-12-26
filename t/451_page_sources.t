#!/usr/bin/perl -w
#
# The developer nodelet's source map: every page lists the Perl file it comes from, and the
# file is there.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;
use Everything::HTML;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;

my ( $pages, %none, %missing ) = (0);
for my $type (qw(superdoc superdocnolinks restricted_superdoc oppressor_superdoc fullpage)) {
    my $T = $DB->getType($type) or next;
    for my $id ( @{ $DB->{dbh}->selectcol_arrayref("SELECT node_id FROM node WHERE type_nodetype=$T->{node_id}") } ) {
        my $page = $DB->getNodeById($id);
        my $name = $APP->titleToPageFile( $page->{title} );
        next unless exists Everything::PureGates->registry->{$name} || -e "/var/everything/ecore/Everything/Page/$name.pm";
        $pages++;
        my @perl = grep { $_->{path} =~ m{\Aecore/} } @{ $APP->buildSourceMap($page)->{components} };
        $none{ $page->{title} } = 1 unless @perl;
        $missing{ $page->{title} } = $_->{path} for grep { !-e "/var/everything/$_->{path}" } @perl;
    }
}
cmp_ok( $pages, '>', 200, 'pages checked' );
is_deeply( \%none,    {}, 'each lists its Perl source' );
is_deeply( \%missing, {}, 'which exists' );

done_testing();
