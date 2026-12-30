#!/usr/bin/perl
# "Don't tell anyone when I was last here": a member's last-seen time is shown to themselves and
# to editors, and to everyone else only when the member hasn't turned the setting on. Read through
# the running app as each kind of visitor. The members and a writeup are planted.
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

my $SEEN = '2026-03-04 05:06:07';
my $hider  = TestSeed::make_user( $DB, $APP, label => 'ls-hide', password => 'blah', lasttime => $SEEN );
my $shower = TestSeed::make_user( $DB, $APP, label => 'ls-show', password => 'blah', lasttime => $SEEN );
my $member = TestSeed::make_user( $DB, $APP, label => 'ls-member', password => 'blah' );
ok( $hider && $shower && $member, 'some members' );

{
    my $n = $DB->getNodeById( $hider->{node_id}, 'force' );
    my $v = Everything::Settings->of($n);
    $v->{hidelastseen} = 1;
    Everything::Settings->save( $n, $v );
    $DB->updateNode( $n, -1 );
}

my $root = $DB->getNode( 'root', 'user' );
my ( $e2node_id, $writeup_id );
my $stamp = "$$ " . time();
$e2node_id  = $DB->insertNode( "ls node $stamp", 'e2node', $root, {}, 1 );
$writeup_id = $DB->insertNode( "ls node $stamp (thing)", 'writeup', $root,
    { parent_e2node => $e2node_id, doctext => 'A writeup.', wrtype_writeuptype => $DB->getNode( 'thing', 'writeuptype' )->{node_id} }, 1 );
{
    my $wu = $DB->getNodeById( $writeup_id, 'force' );
    $wu->{author_user} = $hider->{node_id};
    $DB->updateNode( $wu, -1 );
    $DB->insertIntoNodegroup( $DB->getNodeById( $e2node_id, 'force' ), -1, $wu );
}
ok( $e2node_id && $writeup_id, 'a writeup by the member who hides it' );

END {
    if ($DB) {
        for my $id ( grep {$_} $writeup_id, $e2node_id ) {
            my $n = $DB->getNodeById( $id, 'force' );
            $DB->nukeNode( $n, -1, 1, 1 ) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

sub cookie_for {
    my ($u) = @_;
    return {} unless $u;
    my $row = $DB->sqlSelectHashref( 'n.title, u.passwd', 'node n JOIN user u ON u.user_id=n.node_id', "n.node_id=$u->{node_id}" );
    return { Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}") };
}
my $editor = $DB->getNode( 'genericeditor', 'user' );

sub get_as {
    my ( $who, $path ) = @_;
    my $r = $http->get( "$BASE$path", { headers => cookie_for($who) } );
    return $r->{content} // '';
}
sub json_as { my $c = get_as(@_); return eval { decode_json($c) } || {} }

my @viewers = ( [ 'a signed-out visitor', undef ], [ 'another member', $member ] );

subtest 'the profile' => sub {
    for (@viewers) {
        my ( $label, $who ) = @$_;
        my $d = json_as( $who, "/api/nodes/$hider->{node_id}" );
        is( $d->{node_id}, $hider->{node_id}, "$label reads the profile" );
        ok( !exists $d->{lasttime}, "  without the last-seen time of a member who hides it" );
        $d = json_as( $who, "/api/nodes/$shower->{node_id}" );
        ok( $d->{lasttime}, "  and with it for a member who doesn't" );
    }
    ok( json_as( $editor, "/api/nodes/$hider->{node_id}" )->{lasttime}, 'an editor sees it' );
};

subtest 'the user page' => sub {
    my $page = json_as( $member, "/api/pagestate?node_id=$hider->{node_id}" );
    ok( encode_json($page) !~ /2026-03-04/, 'another member does not find the time in the page data' );
    $page = json_as( $editor, "/api/pagestate?node_id=$hider->{node_id}" );
    ok( encode_json($page) =~ /2026-03-04/, 'an editor does' );
};

subtest 'a writeup by the member' => sub {
    for (@viewers) {
        my ( $label, $who ) = @$_;
        my $d = json_as( $who, "/api/nodes/$writeup_id" );
        is( $d->{node_id}, $writeup_id, "$label reads the writeup" );
        ok( !exists( ( $d->{author} || {} )->{lasttime} ), '  without the author\'s last-seen time' );
        ok( encode_json( json_as( $who, "/api/pagestate?node_id=$e2node_id" ) ) !~ /2026-03-04/, '  nor on its e2node' );
    }
    ok( ( json_as( $editor, "/api/nodes/$writeup_id" )->{author} || {} )->{lasttime}, 'an editor sees it' );
};

subtest 'the XML tickers' => sub {
    my $ticker = get_as( undef, "/node/1372684?user_id=$hider->{node_id},$shower->{node_id}" );
    like( $ticker, qr/<lasttimes>/, 'the time-since ticker answers' );
    unlike( $ticker, qr/lasttime="[^"]+"[^>]*>\s*<e2link node_id="$hider->{node_id}"/, '  without the time of a member who hides it' );
    like( $ticker, qr/lasttime="[^"]+"[^>]*>\s*<e2link node_id="$shower->{node_id}"/, '  and with it for a member who doesn\'t' );
    like( get_as( $editor, "/node/1372684?user_id=$hider->{node_id}" ), qr/lasttime="2026-03-04/, '  an editor sees it' );

    my $finger = get_as( undef, "/node/1098218?finger_id=$hider->{node_id}" );
    like( $finger, qr/<node_id>$hider->{node_id}</, 'the user information ticker answers' );
    unlike( $finger, qr/2026-03-04/, '  without the time' );
    like( get_as( undef, "/node/1098218?finger_id=$shower->{node_id}" ), qr/2026-03-04/, '  and with it for a member who doesn\'t' );
};

# Last: a signed-in request moves the member's own last-seen time forward.
subtest 'the member themselves' => sub {
    ok( json_as( $hider, "/api/nodes/$hider->{node_id}" )->{lasttime}, 'sees their own on their profile' );
    like( get_as( $hider, "/node/1372684" ), qr/<user lasttime="\d/, '  and on the time-since ticker' );
};

done_testing;
