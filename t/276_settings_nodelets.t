#!/usr/bin/perl
# Settings > Nodelets (#4861): Master Control, Neglected Drafts and For Review are offered to
# editors and admins only. A member who already has one keeps it in their list. Pages are read
# through the running app.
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
use TestSeed;

initEverything 'everything';

my $BASE = 'http://localhost';
my $http = HTTP::Tiny->new( timeout => 10 );
my $up   = $http->get("$BASE/api/pagestate");
plan skip_all => 'the app is not answering on localhost' unless $up->{status} && $up->{status} < 500;

my @STAFF  = ( 'For Review', 'Master Control', 'Neglected Drafts' );
my $member = TestSeed::make_user( $DB, $APP, label => 'set-member', password => 'blah' );
my $holder = TestSeed::make_user( $DB, $APP, label => 'set-holder', password => 'blah' );
END { TestSeed::cleanup($DB) if $DB }
{
    my $n = $DB->getNodeById( $holder->{node_id}, 'force' );
    my $v = $APP->getVars($n);
    $v->{nodelets} = '262,1687135,2068913';
    Everything::setVars( $n, $v );
    $DB->updateNode( $n, -1 );
}
my $page_id = $DB->getNode( 'Settings', 'superdoc' )->{node_id};

sub settings_as {
    my ($id) = @_;
    my $row = $DB->sqlSelectHashref( 'n.title, u.passwd', 'node n JOIN user u ON u.user_id=n.node_id', "n.node_id=$id" );
    my $r = $http->get( "$BASE/node/$page_id",
        { headers => { Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}") } } );
    my ($json) = ( $r->{content} // '' ) =~ m{<script id="nodeinfojson"[^>]*>e2 = (.*?)</script>}s;
    my $d = ( eval { decode_json($json) } || {} )->{contentData} || {};
    return ( { map { $_->{title} => 1 } @{ $d->{availableNodelets} || [] } }, [ map { $_->{title} } @{ $d->{nodelets} || [] } ] );
}

subtest 'a member' => sub {
    my ($offered) = settings_as( $member->{node_id} );
    ok( $offered->{$_}, "is offered $_" ) for ( 'Epicenter', 'Random Nodes', 'Everything Developer' );
    ok( !$offered->{$_}, "is not offered $_" ) for @STAFF;
};

subtest 'a member who already has some' => sub {
    my ( $offered, $has ) = settings_as( $holder->{node_id} );
    is_deeply( $has, [ 'Epicenter', 'Master Control', 'For Review' ], 'keeps them in their list' );
    ok( !$offered->{$_}, "is not offered $_" ) for @STAFF;
};

for my $name (qw(genericeditor root)) {
    subtest $name => sub {
        my ($offered) = settings_as( $DB->getNode( $name, 'user' )->{node_id} );
        ok( $offered->{$_}, "is offered $_" ) for @STAFF;
    };
}

done_testing();
