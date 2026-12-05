#!/usr/bin/perl
# The node search's all_nodes and nodegroup_addable scopes serve the admin nodegroup editor, and
# answer admins only. The other scopes are unchanged.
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

sub search_as {
    my ( $user, %params ) = @_;
    my @headers = $user
      ? ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$user->{title}|$user->{passwd}") )
      : ();
    my $qs  = join '&', map { "$_=" . uri_escape_utf8( $params{$_} ) } sort keys %params;
    my $res = $test->request( HTTP::Request::Common::GET( "/api/node_search?$qs", @headers ) );
    return eval { decode_json( $res->content ) } || { http => $res->code };
}

my %who = (
    'a guest'   => undef,
    'a member'  => $DB->getNode( 'normaluser1',   'user' ),
    'an editor' => $DB->getNode( 'genericeditor', 'user' ),
);
my $admin = $DB->getNode( 'root', 'user' );
my $group = $DB->getNode( 'gods', 'usergroup' );

# A draft's title, to search for
my ($draft_title) = $DB->{dbh}->selectrow_array(
    'SELECT title FROM node WHERE type_nodetype = ? ORDER BY node_id LIMIT 1', {}, $DB->getType('draft')->{node_id} );
plan skip_all => 'no draft in dev' unless $draft_title;
my $q = substr( $draft_title, 0, 12 );

for my $scope ( [ 'all_nodes' ], [ 'nodegroup_addable', group_id => $group->{node_id} ] ) {
    my ( $name, %extra ) = @$scope;
    subtest "scope $name" => sub {
        for my $label ( sort keys %who ) {
            my $r = search_as( $who{$label}, q => $q, scope => $name, %extra );
            ok( !$r->{success}, "$label is refused" );
            ok( !@{ $r->{results} || [] }, 'and gets no results' );
        }
        my $r = search_as( $admin, q => 'root', scope => $name, %extra );
        ok( $r->{success}, 'an admin searches it' ) or diag explain $r;
        is( $r->{scope}, $name, 'in that scope' );
    };
}

subtest 'the other scopes are unchanged' => sub {
    my $r = search_as( undef, q => 'root', scope => 'users' );
    ok( $r->{success} && grep( { $_->{title} eq 'root' } @{ $r->{results} } ), 'a guest finds a user' );
    $r = search_as( $who{'a member'}, q => 'tomato', scope => 'e2nodes' );
    ok( $r->{success}, 'a member searches e2nodes' );
    $r = search_as( $who{'a member'}, q => $q, scope => 'all' );
    ok( $r->{success}, 'and the site-wide search' );
    ok( !grep( { $_->{title} eq $draft_title } @{ $r->{results} || [] } ), 'which leaves drafts out' );
};

done_testing();
