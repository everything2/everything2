#!/usr/bin/perl
# Small page fixes (#4873), checked through the real routes:
#   - Everything's Most Wanted takes an outlaw title containing & or a quote;
#   - a member who can't cloak can still uncloak (and still can't cloak);
#   - Decloaker only offers "Back into the shadows" to members who can cloak;
#   - Display Categories offers a next page only when there is one;
#   - Old Writeup Settings opens a Settings tab that exists.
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
my $sheriff = TestSeed::make_user( $DB, $APP, label => 'fix-sheriff', password => 'blah',
    experience => 50000, numwriteups => 100, GP => 10000 );
my $newbie  = TestSeed::make_user( $DB, $APP, label => 'fix-newbie', password => 'blah' );
ok( $sheriff && $newbie, 'a member who can post bounties, and a new member' );

my ( @nodes, $sheriff_title );
END {
    if ($DB) {
        for my $setting ( 'outlaws', 'bounties', 'bounty comments' ) {
            my $n = $DB->getNode( $setting, 'setting' ) or next;
            my $v = Everything::Settings->of($n);
            if ( $sheriff_title && exists $v->{$sheriff_title} ) { delete $v->{$sheriff_title}; Everything::Settings->save( $n, $v ); }
        }
        $DB->nukeNode( $DB->getNodeById( $_, 'force' ), -1, 0, 1 ) for grep { $_ } @nodes;
        TestSeed::cleanup($DB);
    }
}
$sheriff_title = $sheriff->{title};

sub cookie_for {
    my ($who) = @_;
    my $row = $DB->getNodeById( $who->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
}
sub post_json {
    my ( $who, $path, $body ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST( $path, Cookie => cookie_for($who),
        'Content-Type' => 'application/json', Content => encode_json($body) ) );
    return ( $res->code, eval { decode_json( $res->content ) } || {} );
}
sub page_data {
    my ( $who, $title ) = @_;
    my $node = $DB->getNode( $title, 'superdoc' ) || $DB->getNode( $title, 'restricted_superdoc' )
        || $DB->getNode( $title, 'oppressor_superdoc' );
    my $res = $test->request( HTTP::Request::Common::GET(
        "/api/pagestate?node_id=$node->{node_id}", Cookie => cookie_for($who) ) );
    return ( eval { decode_json( $res->content ) } || {} )->{contentData} || {};
}

# ---- Everything's Most Wanted: a title with & and a quote ----
{
    my $outlaw = qq{Salt & Pepper's "Best" $$};
    push @nodes, $DB->insertNode( $outlaw, 'e2node', $root, {}, 1 );
    my ( $code, $r ) = post_json( $sheriff, '/api/bounties', { outlaw => $outlaw, reward => 0, comment => 'fill me' } );
    is( $code, 200, 'posting a bounty answers 200' );
    ok( $r->{success}, 'a bounty on a title with & and a quote is posted' ) or diag explain $r;
    my $outlaws = Everything::Settings->of( $DB->getNode( 'outlaws', 'setting', 'force' ) );
    is( $outlaws->{$sheriff_title}, "[$outlaw]", '  and the board links the title as written' );

    ( $code, $r ) = post_json( $sheriff, '/api/bounties/remove', {} );
    ok( $r->{success}, '  and the sheriff can take it down again' ) or diag explain $r;
}

# ---- Cloaking: anyone signed in can uncloak; cloaking still takes permission ----
{
    my $n = $DB->getNodeById( $newbie->{node_id}, 'force' );
    ok( !$APP->get_blessed_node($n)->can_cloak, 'the new member cannot cloak' );
    my ( $code, $r ) = post_json( $newbie, '/api/chatroom/set_cloaked', { cloaked => 0 } );
    is( $code, 200, 'they can uncloak' );
    ok( $r->{success}, '  successfully' ) or diag explain $r;
    is( $r->{otherUsersData}{canCloak}, 0, '  and Decloaker offers them no way back into the shadows' );
    ( $code, $r ) = post_json( $newbie, '/api/chatroom/set_cloaked', { cloaked => 1 } );
    ok( !$r->{success}, 'but still cannot cloak' );
    like( $r->{error} // '', qr/permission to cloak/, '  and are told why' );

    is( Everything::OtherUsers->new( viewer => $APP->node_by_name( 'root', 'user' ) )->data->{canCloak}, 1, 'Decloaker does offer it to a member who can cloak' );
}

# ---- Display Categories: a full last page has no next page ----
{
    my $size = 50;
    my $type = $DB->getType('category');
    for my $i ( 1 .. $size ) {
        my $id = $DB->insertNode( sprintf( 'e2eseed fix %s category %02d', $$, $i ), 'category', $root, {}, 1 );
        my $c  = $DB->getNodeById( $id, 'force' );
        $c->{author_user} = $sheriff->{node_id};
        $DB->updateNode( $c, -1 );
        push @nodes, $id;
    }
    my $listing = sub {
        my ($more) = @_;
        my $path = '/api/display_categories?m=' . uri_escape_utf8($sheriff_title) . $more;
        return eval { decode_json( $test->request( HTTP::Request::Common::GET( $path, cookie_for($sheriff) ) )->content ) } || {};
    };
    my $d = $listing->('');
    is( scalar @{ $d->{categories} || [] }, $size, 'exactly one full page of categories' );
    ok( !$d->{hasMore}, '  and no next page is offered' );

    my $id = $DB->insertNode( "e2eseed fix $$ category 51", 'category', $root, {}, 1 );
    my $c  = $DB->getNodeById( $id, 'force' );
    $c->{author_user} = $sheriff->{node_id};
    $DB->updateNode( $c, -1 );
    push @nodes, $id;
    $d = $listing->('');
    is( scalar @{ $d->{categories} || [] }, $size, 'one more category still shows a page of 50' );
    ok( $d->{hasMore}, '  and now offers the next page' );
    my $next = $listing->('&p=1');
    is( scalar @{ $next->{categories} || [] }, 1, '  which holds the last one' );
}

# ---- Old Writeup Settings: opens a tab that exists ----
{
    my %tabs = map { $_ => 1 } qw(settings advanced nodelets notifications admin profile);
    my $tab = page_data( $newbie, 'Old Writeup Settings' )->{defaultTab} // '';
    ok( $tabs{$tab}, "Old Writeup Settings opens the '$tab' tab, which exists" );
}

done_testing();
