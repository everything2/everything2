#!/usr/bin/perl
# In-place node edits through the /api/<type>/:id/action/update routes: each type's API edits its
# own type, for signed-in users, where that API supports editing. Every node here is planted by the
# test and removed afterwards.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $root  = $DB->getNode( 'root', 'user' );
my $guest = $DB->getNodeById( $Everything::CONF->guest_user );
my $stamp = "nodeupd $$ " . time();
my @planted;
END {
    if ($DB) {
        for my $id ( reverse @planted ) {
            my $n = $DB->getNodeById( $id, 'force' ) or next;
            $DB->nukeNode( $n, -1, 1 );
        }
        TestSeed::cleanup($DB);
    }
}

my $author = TestSeed::make_user( $DB, $APP, label => 'upd-author', password => 'blah' );
my $owner  = TestSeed::make_user( $DB, $APP, label => 'upd-owner',  password => 'blah' );
ok( $author && $owner, 'two members' );

sub plant {
    my ( $title, $type, $by, $data ) = @_;
    my $id = $DB->insertNode( "$stamp $title", $type, $root, $data || {}, 1 );    # setup only
    push @planted, $id if $id;
    $DB->sqlUpdate( 'node', { author_user => $by->{node_id} }, "node_id=$id" ) if $id && $by;
    $DB->getNodeById( $id, 'force' ) if $id;    # refresh the cached copy
    return $id;
}

my $category = plant( 'category', 'category', $guest,  { doctext => 'original category text' } );
my $mine     = plant( 'my category', 'category', $author, { doctext => 'original own category text' } );
my $e2node   = plant( 'e2node', 'e2node', $author );
my $other    = plant( 'other e2node', 'e2node', $author );
my $writeup  = plant( 'writeup', 'writeup', $author, { parent_e2node => $e2node, doctext => 'original writeup text' } );
my $group    = plant( 'usergroup', 'usergroup', $owner, { doctext => 'original group text' } );
ok( $category && $mine && $e2node && $other && $writeup && $group, 'planted nodes' );

sub cookie_for {
    my ($user) = @_;
    return () unless $user;
    my $row = $DB->getNodeById( $user->{node_id}, 'force' );
    return ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}") );
}

sub edit {
    my ( $user, $path, $body ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        $path, cookie_for($user), 'Content-Type' => 'application/json', Content => encode_json($body) ) );
    return eval { decode_json( $res->content ) } || {};
}

sub doctext   { scalar $DB->{dbh}->selectrow_array( 'SELECT doctext FROM document WHERE document_id = ?', {}, $_[0] ) }
sub wu_field  { scalar $DB->{dbh}->selectrow_array( "SELECT $_[1] FROM writeup WHERE writeup_id = ?", {}, $_[0] ) }

# Signed out
for my $api (qw(nodes e2nodes writeups users usergroups nodegroups)) {
    my $r = edit( undef, "/api/$api/$category/action/update", { doctext => 'changed' } );
    ok( !$r->{node_id}, "signed out, /api/$api does not edit" );
}
is( doctext($category), 'original category text', 'the category text is unchanged' );

# The generic and mismatched-type APIs
for my $api (qw(nodes e2nodes nodegroups usergroups users)) {
    my $r = edit( $author, "/api/$api/$writeup/action/update",
        { doctext => "changed via $api", parent_e2node => $other, notnew => 1 } );
    ok( !$r->{node_id}, "the writeup's author can't edit it through /api/$api" );
}
is( doctext($writeup), 'original writeup text', 'the writeup text is unchanged' );
is( wu_field( $writeup, 'parent_e2node' ), $e2node, 'it is still under its e2node' );
ok( !wu_field( $writeup, 'notnew' ), 'and still listed in New Writeups' );

my $r = edit( $author, "/api/writeups/$mine/action/update", { doctext => 'changed' } );
ok( !$r->{node_id}, 'the writeups API does not edit a category' );
is( doctext($mine), 'original own category text', 'the category text is unchanged' );

# APIs without in-place editing
$r = edit( $author, "/api/users/$author->{node_id}/action/update", { doctext => 'changed bio' } );
ok( !$r->{node_id}, 'the users API has no in-place edit' );
isnt( doctext( $author->{node_id} ), 'changed bio', 'the profile text is unchanged' );

$r = edit( $owner, "/api/usergroups/$group/action/update", { doctext => 'changed' } );
ok( !$r->{node_id}, 'the usergroups API has no in-place edit' );
is( doctext($group), 'original group text', 'the group text is unchanged' );

# Editing a writeup the usual way
$r = edit( $author, "/api/writeups/$writeup/action/update", { doctext => 'edited writeup text' } );
is( $r->{node_id}, $writeup, 'the author edits their writeup' ) or diag explain $r;
is( doctext($writeup), 'edited writeup text', 'and the new text is saved' );

$r = edit( $author, "/api/writeups/$writeup/action/update", { parent_e2node => $other } );
is( $r->{error}, 'parent_change_not_allowed', 'moving it is still left to the reparent tool' );
is( wu_field( $writeup, 'parent_e2node' ), $e2node, 'so it stays put' );

done_testing();
