#!/usr/bin/perl
# Opening a node by id or title (the page itself and /api/pagestate) follows the node's own read
# rule: a private collaboration is for its members, a discussion for its usergroup. Everything here
# is planted and removed by the test.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $root   = $DB->getNode( 'root', 'user' );
my $editor = $DB->getNode( 'genericeditor', 'user' );
my $gods   = $DB->getNode( 'gods', 'usergroup' );
plan skip_all => 'missing seed nodes' unless $root && $editor && $gods;

# Collaboration membership needs the collaboration nodetype to inherit usergroup's group table
# (prod stores '' there, which inherits; a NULL does not).
my $collab_is_group = $DB->isGroup( $DB->getType('collaboration') ) ? 1 : 0;

my $stamp    = "readrule $$ " . time();
my $member   = TestSeed::make_user( $DB, $APP, label => 'rr-member',   password => 'blah' );
my $outsider = TestSeed::make_user( $DB, $APP, label => 'rr-outsider', password => 'blah' );
ok( $member && $outsider, 'a collaboration member and an outsider' );

my @planted;
END {
    if ($DB) {
        for my $id ( reverse @planted ) {
            my $n = $DB->getNodeById( $id, 'force' ) or next;
            $DB->nukeNode( $n, -1, 1, 1 );
        }
        TestSeed::cleanup($DB);
    }
}

sub plant {
    my ( $title, $type, $data ) = @_;
    my $id = $DB->insertNode( "$stamp $title", $type, $root, $data || {}, 1 );    # setup only
    push @planted, $id if $id;
    return $id;
}

my %title = map { $_ => "$stamp $_" } ( 'private collaboration', 'public collaboration', 'gods discussion' );
my $private = plant( 'private collaboration', 'collaboration', { doctext => 'members only', public => 0 } );
my $public  = plant( 'public collaboration',  'collaboration', { doctext => 'for everyone', public => 1 } );
my $debate  = plant( 'gods discussion', 'debate', { doctext => 'gods only', restricted => $gods->{node_id} } );
ok( $private && $public && $debate, 'planted a private and a public collaboration, and a discussion for gods' );
$DB->insertIntoNodegroup( $DB->getNodeById( $private, 'force' ), -1, $member );

sub cookie_for {
    my ($user) = @_;
    return () unless $user;
    my $row = $DB->getNodeById( $user->{node_id}, 'force' );
    return ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}") );
}

sub shows {
    my ( $who, $path, $text ) = @_;
    my $res = $test->request( HTTP::Request::Common::GET( $path, cookie_for($who) ) );
    return index( $res->decoded_content // $res->content, $text ) >= 0 ? 1 : 0;
}

# A title lookup echoes the requested path in places (the admin search form), so judge it by the
# page it lands on.
sub lands_on {
    my ( $who, $path, $text ) = @_;
    my $res = $test->request( HTTP::Request::Common::GET( $path, cookie_for($who) ) );
    my ($page_title) = ( $res->decoded_content // '' ) =~ m{<title>(.*?)</title>}s;
    return index( $page_title // '', $text ) >= 0 ? 1 : 0;
}

my @viewers = (
    [ 'a guest',               undef ],
    [ 'a member who is not in it', $outsider ],
    [ 'a collaboration member', $member ],
    [ 'an editor',             $editor ],
    [ 'an admin',              $root ],
);

my %expect = (
    'private collaboration' => { 'a guest' => 0, 'a member who is not in it' => 0, 'a collaboration member' => 1, 'an editor' => 1, 'an admin' => 1 },
    'public collaboration'  => { 'a guest' => 1, 'a member who is not in it' => 1, 'a collaboration member' => 1, 'an editor' => 1, 'an admin' => 1 },
    'gods discussion'       => { 'a guest' => 0, 'a member who is not in it' => 0, 'a collaboration member' => 0, 'an editor' => 0, 'an admin' => 1 },
);
my %id = ( 'private collaboration' => $private, 'public collaboration' => $public, 'gods discussion' => $debate );

for my $what ( sort keys %expect ) {
    for my $v (@viewers) {
        my ( $label, $who ) = @$v;
        my $want = $expect{$what}{$label};
        if ( $label eq 'a collaboration member' && $what eq 'private collaboration' && !$collab_is_group ) {
          SKIP: { skip 'collaborations are not group nodes in this database', 3 }
            next;
        }
        my $verb = $want ? 'sees' : 'does not see';
        is( shows( $who, "/api/pagestate?node_id=$id{$what}", $title{$what} ), $want, "$label $verb the $what in pagestate" );
        is( shows( $who, "/?node_id=$id{$what}", $title{$what} ), $want, "$label $verb the $what on its page" );
        is( lands_on( $who, '/title/' . uri_escape_utf8( $title{$what} ), $title{$what} ), $want, "$label $verb the $what by title" );
    }
}

done_testing();
