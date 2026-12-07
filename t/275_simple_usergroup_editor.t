#!/usr/bin/perl
# Simple Usergroup Editor (#4844): a group's owner sees the groups they own and the members of the
# one they pick; anyone else who isn't staff has nothing to edit. Pages are read through the
# running app. The members and the groups are planted.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use HTTP::Tiny;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::Page::simple_usergroup_editor;
use MockRequest;
use TestSeed;

initEverything 'everything';

my $BASE = 'http://localhost';
my $http = HTTP::Tiny->new( timeout => 10 );
my $up   = $http->get("$BASE/api/pagestate");
plan skip_all => 'the app is not answering on localhost' unless $up->{status} && $up->{status} < 500;

my $SEEN   = '2026-03-04 05:06:07';
my $owner  = TestSeed::make_user( $DB, $APP, label => 'sue-owner', password => 'blah' );
my $other  = TestSeed::make_user( $DB, $APP, label => 'sue-other', password => 'blah' );
my $shower = TestSeed::make_user( $DB, $APP, label => 'sue-show', lasttime => $SEEN );
my $hider  = TestSeed::make_user( $DB, $APP, label => 'sue-hide', lasttime => $SEEN );
{
    my $n = $DB->getNodeById( $hider->{node_id}, 'force' );
    my $v = $APP->getVars($n);
    $v->{hidelastseen} = 1;
    Everything::setVars( $n, $v );
    $DB->updateNode( $n, -1 );
}

my $root   = $DB->getNode( 'root', 'user' );
my $stamp  = "$$ " . time();
my @groups = map { $DB->insertNode( "sue $_ $stamp", 'usergroup', $root, {}, 1 ) } qw(owned unowned);
my ( $owned, $unowned ) = @groups;
END {
    if ($DB) {
        for my $id ( grep {$_} @groups ) {
            my $n = $DB->getNodeById( $id, 'force' );
            $DB->nukeNode( $n, -1, 1, 1 ) if $n;
        }
        TestSeed::cleanup($DB);
    }
}
$DB->insertIntoNodegroup( $DB->getNodeById( $owned, 'force' ), -1, [ map { $_->{node_id} } $owner, $shower, $hider ] );
$DB->setNodeParam( $DB->getNodeById( $owned, 'force' ), 'usergroup_owner', $owner->{node_id} );
my $page_id = $DB->getNode( 'simple usergroup editor', 'superdoc' )->{node_id};

sub page_as {
    my ( $who, $group ) = @_;
    my %headers;
    if ($who) {
        my $row = $DB->sqlSelectHashref( 'n.title, u.passwd', 'node n JOIN user u ON u.user_id=n.node_id', "n.node_id=$who->{node_id}" );
        $headers{Cookie} = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
    }
    my $r = $http->get( "$BASE/node/$page_id" . ( $group ? "?for_usergroup=$group" : '' ), { headers => \%headers } );
    my ($json) = ( $r->{content} // '' ) =~ m{<script id="nodeinfojson"[^>]*>e2 = (.*?)</script>}s;
    return ( eval { decode_json($json) } || {} )->{contentData} || {};
}

subtest 'the owner' => sub {
    my $d = page_as($owner);
    is_deeply( [ map { $_->{node_id} } @{ $d->{usergroups} || [] } ], [$owned], 'is offered the group they own, and no other' );

    $d = page_as( $owner, $owned );
    is( ( $d->{selected_usergroup} || {} )->{node_id}, $owned, 'opens it' );
    my %m = map { $_->{node_id} => $_ } @{ $d->{members} || [] };
    is( scalar( keys %m ), 3, '  and sees its members' );
    is( ( $m{ $shower->{node_id} } || {} )->{lasttime}, $SEEN, '  with when a member was last here' );
    ok( $m{ $hider->{node_id} } && !$m{ $hider->{node_id} }{lasttime}, '  unless that member keeps it to themselves' );

    $d = page_as( $owner, $unowned );
    ok( $d->{usergroups} && !$d->{selected_usergroup}, 'a group they don\'t own does not open' );
};

subtest 'everyone else' => sub {
    ok( page_as( $other, $owned )->{no_access}, 'a member who owns no group has nothing to edit' );
    ok( page_as( undef,  $owned )->{no_access}, 'nor does a signed-out visitor' );
    my $d = page_as( $DB->getNode( 'genericeditor', 'user' ), $unowned );
    is( ( $d->{selected_usergroup} || {} )->{node_id}, $unowned, 'an editor opens any ordinary group' );
};

# The usergroups API leaves staff groups to admins, whoever owns them; the page offers the same.
subtest 'a staff group' => sub {
    no warnings qw(redefine once);
    local *Everything::Application::is_admin_managed_usergroup = sub { return $_[1] eq "sue owned $stamp" ? 1 : 0 };
    my $req = MockRequest->new( node_id => $owner->{node_id}, title => $owner->{title},
        nodedata => $DB->getNodeById( $owner->{node_id}, 'force' ), query_params => { for_usergroup => $owned } );
    ok( Everything::Page::simple_usergroup_editor->new->buildReactData($req)->{no_access}, 'is not offered to its owner' );
};

done_testing;
