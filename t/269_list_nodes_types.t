#!/usr/bin/perl
# List Nodes of Type: the API lists the types the page offers each role, and for types whose
# nodes each have their own read rule, only the nodes the viewer can read (and counts only those).
# Through the real /api/list_nodes route. Users and nodes here are planted.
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

my $root    = $DB->getNode( 'root', 'user' );
my $edev    = $DB->getNode( 'edev', 'usergroup' );
my $editors = $DB->getNode( 'Content Editors', 'usergroup' );
my $gods    = $DB->getNode( 'gods', 'usergroup' );
my $private = $DB->getNode( 'private', 'publication_status' );
plan skip_all => 'missing seed nodes' unless $root && $edev && $editors && $gods && $private;

my $stamp     = "listnodes $$ " . time();
my $developer = TestSeed::make_user( $DB, $APP, label => 'ln-dev',    password => 'blah' );
my $editor    = TestSeed::make_user( $DB, $APP, label => 'ln-editor', password => 'blah' );
my $author    = TestSeed::make_user( $DB, $APP, label => 'ln-author' );
ok( $developer && $editor && $author, 'a developer, an editor and a draft author' );
$DB->insertIntoNodegroup( $edev,    -1, $developer );
$DB->insertIntoNodegroup( $editors, -1, $editor );

my @planted;
END {
    if ($DB) {
        for my $id ( reverse @planted ) {
            my $n = $DB->getNodeById( $id, 'force' ) or next;
            $DB->nukeNode( $n, -1, 1, 1 );
        }
        $DB->removeFromNodegroup( $DB->getNode( 'edev', 'usergroup' ), $developer, -1 ) if $developer;
        $DB->removeFromNodegroup( $DB->getNode( 'Content Editors', 'usergroup' ), $editor, -1 ) if $editor;
        TestSeed::cleanup($DB);
    }
}

sub plant {
    my ( $title, $type, $by, $data ) = @_;
    my $id = $DB->insertNode( "$stamp $title", $type, $by, $data || {}, 1 );    # setup only
    push @planted, $id if $id;
    return $id;
}

my $draft   = plant( 'private draft', 'draft', $DB->getNodeById( $author->{node_id}, 'force' ),
    { doctext => 'not yet', publication_status => $private->{node_id} } );
my $collab  = plant( 'private collaboration', 'collaboration', $root, { doctext => 'members only', public => 0 } );
my $open    = plant( 'public collaboration', 'collaboration', $root, { doctext => 'for everyone', public => 1 } );
my $debate  = plant( 'gods discussion', 'debate', $root, { doctext => 'gods only', restricted => $gods->{node_id} } );
my $comment = plant( 'gods comment', 'debatecomment', $root,
    { doctext => 'gods only', restricted => $gods->{node_id} } );
ok( $draft && $collab && $open && $debate && $comment, 'planted a private draft, collaborations and a gods discussion' );

sub cookie_for {
    my ($user) = @_;
    my $row = $DB->getNodeById( $user->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
}

# The list for one type as this user, all pages of it
sub list_as {
    my ( $user, $type ) = @_;
    my $type_id = $DB->getType($type)->{node_id};
    my ( @titles, $total, $ok, $body ) = ();
    my $offset = 0;
    while (1) {
        my $res = $test->request( HTTP::Request::Common::GET(
            "/api/list_nodes/list?type_id=$type_id&sort1=idD&offset=$offset", Cookie => cookie_for($user) ) );
        $body .= $res->decoded_content // '';
        my $data = eval { decode_json( $res->content ) } || {};
        $ok    = $data->{success};
        $total = $data->{total};
        last unless $ok && @{ $data->{nodes} || [] };
        push @titles, map { $_->{title} } @{ $data->{nodes} };
        $offset += $data->{page_size};
        last if $offset >= $total;
    }
    return { ok => $ok, total => $total, titles => \@titles, body => $body // '' };
}

sub mine { my ($l) = @_; return scalar grep { index( $_, $stamp ) == 0 } @{ $l->{titles} } }

# Types the page doesn't offer the user
my $l = list_as( $developer, 'draft' );
ok( !$l->{ok}, 'drafts are not listed' );
unlike( $l->{body}, qr/\Q$stamp\E/, '  and no draft titles come back' );

ok( !list_as( $developer, 'restricted_superdoc' )->{ok}, 'a developer does not list admin pages' );
ok( !list_as( $developer, 'oppressor_superdoc' )->{ok},  'a developer does not list editor pages' );
ok( !list_as( $developer, 'debatecomment' )->{ok},       'a developer does not list discussions' );
ok( !list_as( $editor, 'restricted_superdoc' )->{ok},    'an editor does not list admin pages' );

# Types it does
ok( list_as( $editor, 'oppressor_superdoc' )->{ok}, 'an editor lists editor pages' );
ok( list_as( $developer, 'nodetype' )->{ok},        'a developer lists nodetypes' );

# Row by row: a developer sees the public collaboration, not the private one
$l = list_as( $developer, 'collaboration' );
ok( $l->{ok}, 'a developer lists collaborations' );
ok( ( grep { $_ eq "$stamp public collaboration" } @{ $l->{titles} } ), '  including a public one' );
ok( !( grep { $_ eq "$stamp private collaboration" } @{ $l->{titles} } ), '  but not a private one' );
is( $l->{total}, scalar @{ $l->{titles} }, '  and the count matches the list' );

$l = list_as( $editor, 'collaboration' );
is( mine($l), 2, 'an editor lists both collaborations' );

for my $type (qw(debate debatecomment)) {
    $l = list_as( $editor, $type );
    ok( $l->{ok}, "an editor lists ${type}s" );
    is( mine($l), 0, "  but not one for gods" );
    is( $l->{total}, scalar @{ $l->{titles} }, '  and the count matches the list' );
}

done_testing();
