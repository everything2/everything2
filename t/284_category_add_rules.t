#!/usr/bin/perl
# Who can add to a category (#4872): signed in, and Level 2 or a content editor; then the
# category's own rule (public, your own, your usergroup's; editors anywhere). Creating one takes
# the same first step. Checked through the real /api/category routes and Create Category's
# /api/pagestate data, plus the shared Application helpers that Display Categories uses.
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

my $newbie = TestSeed::make_user( $DB, $APP, label => 'cat-newbie', password => 'blah' );
my $member = TestSeed::make_user( $DB, $APP, label => 'cat-member', password => 'blah',
    experience => 50000, numwriteups => 100 );
my $editor = TestSeed::make_user( $DB, $APP, label => 'cat-editor', password => 'blah' );
ok( $newbie && $member && $editor, 'a new member, a Level 2+ member and a new editor' );

my $editors = $DB->getNode( 'content editors', 'usergroup' );
$DB->insertIntoNodegroup( $editors, -1, $editor );

my ( @categories, $group );
END {
    if ($DB) {
        my $lt = $DB->getNode( 'category', 'linktype' );
        for my $c (@categories) {
            $DB->sqlDelete( 'links', "from_node=$c->{node_id} AND linktype=$lt->{node_id}" );
            $DB->nukeNode( $DB->getNodeById( $c->{node_id}, 'force' ), -1, 0, 1 );
        }
        $DB->removeFromNodegroup( $editors, $editor, -1 ) if $editor;
        $DB->nukeNode( $DB->getNodeById( $group->{node_id}, 'force' ), -1, 0, 1 ) if $group;
        TestSeed::cleanup($DB);
    }
}

# Categories owned by: Guest User (public), each member, and a usergroup the Level 2 member is in.
my $guest = $DB->getNodeById( $Everything::CONF->guest_user );
my $root  = $DB->getNode( 'root', 'user' );
my $gid   = $DB->insertNode( "e2eseed cat group $$", 'usergroup', $root, {}, 1 );
$group = $DB->getNodeById( $gid, 'force' );
$DB->insertIntoNodegroup( $group, -1, $member );

sub category {
    my ( $label, $owner ) = @_;
    my $id = $DB->insertNode( "e2eseed $label category $$", 'category', $root, {}, 1 );
    my $c  = $DB->getNodeById( $id, 'force' );
    $c->{author_user} = $owner->{node_id};
    $DB->updateNode( $c, -1 );
    $c = $DB->getNodeById( $id, 'force' );
    push @categories, $c;
    return $c;
}
my $public   = category( 'public', $guest );
my $newbies  = category( 'newbie', $newbie );
my $members  = category( 'member', $member );
my $groups   = category( 'group',  $group );
my $target   = $DB->getNode( 'Perfect sourdough bread technique', 'e2node' )
    || $DB->getNodeById( $DB->sqlSelect( 'node_id', 'node', 'type_nodetype=' . $DB->getId( $DB->getType('e2node') ) . ' LIMIT 1' ) );
ok( $target, 'something to add' );

sub cookie_for {
    my ($who) = @_;
    my $row = $DB->getNodeById( $who->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
}
sub category_api {
    my ( $who, $method, $route, $body ) = @_;
    my $req = $method eq 'GET'
        ? HTTP::Request::Common::GET( "/api/category/$route", Cookie => cookie_for($who) )
        : HTTP::Request::Common::POST( "/api/category/$route", Cookie => cookie_for($who),
            'Content-Type' => 'application/json', Content => encode_json($body) );
    my $res = $test->request($req);
    is( $res->code, 200, "  $route answers 200" );
    return eval { decode_json( $res->content ) } || {};
}
sub add_to {
    my ( $who, $cat ) = @_;
    return category_api( $who, 'POST', 'add_member', { category_id => $cat->{node_id}, node_id => $target->{node_id} } );
}
sub in_category {
    my ($cat) = @_;
    my $lt = $DB->getNode( 'category', 'linktype' );
    return $DB->sqlSelect( 'COUNT(*)', 'links',
        "from_node=$cat->{node_id} AND to_node=$target->{node_id} AND linktype=$lt->{node_id}" ) + 0;
}

cmp_ok( $APP->getLevel( $DB->getNodeById( $newbie->{node_id}, 'force' ) ), '<', 2, 'the new member is below Level 2' );
cmp_ok( $APP->getLevel( $DB->getNodeById( $member->{node_id}, 'force' ) ), '>=', 2, 'the member is Level 2 or more' );
cmp_ok( $APP->getLevel( $DB->getNodeById( $editor->{node_id}, 'force' ) ), '<', 2, 'the editor is below Level 2' );

# Below Level 2: nothing, not even their own category
for my $cat ( $public, $newbies ) {
    my $r = add_to( $newbie, $cat );
    ok( !$r->{success}, "a member below Level 2 can't add to the $cat->{title}" );
    like( $r->{error}, qr/Level 2/, '  and is told they need Level 2' );
    is( in_category($cat), 0, '  and nothing is added' );
}
my $list = category_api( $newbie, 'GET', 'list' );
ok( !$list->{success}, "below Level 2, the list of categories to add to is refused" );
like( $list->{error}, qr/Level 2/, '  with the same reason' );

# Level 2: public, their own, their usergroup's; not someone else's
for my $cat ( $public, $members, $groups ) {
    my $r = add_to( $member, $cat );
    ok( $r->{success}, "a Level 2 member adds to the $cat->{title}" ) or diag explain $r;
    is( in_category($cat), 1, '  and it is there' );
}
my $r = add_to( $member, $newbies );
ok( !$r->{success}, "a Level 2 member can't add to someone else's own category" );
like( $r->{error}, qr/cannot add to this category/, '  and is told so' );
is( in_category($newbies), 0, '  and nothing is added' );
ok( category_api( $member, 'GET', 'list' )->{success}, 'a Level 2 member gets the list of categories to add to' );

# Editors: anywhere, whatever their level
$r = add_to( $editor, $newbies );
ok( $r->{success}, "an editor below Level 2 adds to someone else's category" ) or diag explain $r;
is( in_category($newbies), 1, '  and it is there' );

# Creating a category: the same Level 2 / editor rule
sub category_named { $DB->getNode( $_[0], 'category' ) }
sub create_page {
    my ($who) = @_;
    my $cc  = $DB->getNode( 'Create Category', 'superdoc' );
    my $res = $test->request( HTTP::Request::Common::GET( "/api/pagestate?node_id=$cc->{node_id}", Cookie => cookie_for($who) ) );
    return ( eval { decode_json( $res->content ) } || {} )->{contentData} || {};
}
my $wanted = "e2eseed newbie made category $$";
$r = category_api( $newbie, 'POST', 'create', { title => $wanted } );
ok( !$r->{success}, "a member below Level 2 can't create a category" );
like( $r->{error}, qr/Level 2/, '  and is told they need Level 2' );
ok( !category_named($wanted), '  and none is made' );
my $page = create_page($newbie);
is( $page->{state}, 'needs_level', '  Create Category tells them so' );
ok( !exists $page->{usergroups}, '  and sends no form data' );

for my $who ( [ 'a Level 2 member', $member ], [ 'an editor below Level 2', $editor ] ) {
    my ( $label, $u ) = @$who;
    my $title = "e2eseed $u->{node_id} made category $$";
    $r = category_api( $u, 'POST', 'create', { title => $title } );
    ok( $r->{success}, "$label creates a category" ) or diag explain $r;
    my $made = category_named($title);
    ok( $made, '  and it is made' );
    push @categories, $made if $made;
    $page = create_page($u);
    ok( !$page->{needs_level} && $page->{usergroups}, '  and Create Category shows them the form' );
}

# The shared helpers Display Categories and Create Category read
my $n = $DB->getNodeById( $newbie->{node_id}, 'force' );
my $m = $DB->getNodeById( $member->{node_id}, 'force' );
my $e = $DB->getNodeById( $editor->{node_id}, 'force' );
ok( !$APP->can_add_to_categories($n), 'can_add_to_categories: no below Level 2' );
ok( $APP->can_add_to_categories($m),  '  yes at Level 2' );
ok( $APP->can_add_to_categories($e),  '  yes for an editor' );
ok( !$APP->can_add_to_categories($guest), '  no for Guest User' );
ok( $APP->can_add_to_category( $m, $public ) && $APP->can_add_to_category( $m, $groups ), 'can_add_to_category: public and your usergroup' );
ok( !$APP->can_add_to_category( $m, $newbies ), "  not someone else's" );
ok( !$APP->can_add_to_category( $n, $newbies ), '  not even your own, below Level 2' );

# A title made only of characters titles can't have is no title (#840)
for my $title ( '[]', '?', ' <|> ', '' ) {
    my $made = category_api( $member, 'POST', 'create', { title => $title } );
    ok( !$made->{success}, "no category is made called '$title'" );
    is( $made->{error}, 'title is required', '  and it says why' );
}

done_testing();
