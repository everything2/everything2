#!/usr/bin/perl
# A maintenance node's page names the nodetype it maintains (#4763).
#
# The page read the title off a blessed node as a hash key, where it isn't, so it always fell
# back to "Nodetype <id>".
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $root   = $DB->getNode( 'root', 'user' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$root->{title}|$root->{passwd}");

my $rows = $DB->{dbh}->selectall_arrayref(
    'SELECT m.maintenance_id, m.maintain_nodetype, t.title FROM maintenance m
       LEFT JOIN node t ON t.node_id = m.maintain_nodetype ORDER BY m.maintenance_id');
plan skip_all => 'no maintenance nodes' unless @$rows;

for my $row (@$rows) {
    my ( $id, $type_id, $type_title ) = @$row;
    my $res  = $test->request( HTTP::Request::Common::GET( "/api/pagestate?node_id=$id", Cookie => $cookie ) );
    my $page = ( eval { JSON->new->decode( $res->content ) } || {} )->{contentData}{maintenance} || {};
    my $name = $DB->getNodeById($id)->{title};
    is( $page->{maintain_nodetype}, $type_id, "$name: maintains nodetype $type_id" );
    is( $page->{maintain_nodetype_title}, $type_title, "$name: named " . ( $type_title // '(missing)' ) );
}

done_testing();
