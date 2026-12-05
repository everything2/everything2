#!/usr/bin/perl
# Weblogs list a linked node only for viewers who can read it, wherever the weblog is shown, and a
# node goes on a weblog only if the poster can read it.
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

my $root   = $DB->getNode( 'root',       'user' );
my $dev    = $DB->getNode( 'genericdev', 'user' );     # in edev and clientdev; not an editor
my $edev   = $DB->getNode( 'edev',       'usergroup' );
my $cdev   = $DB->getNode( 'clientdev',  'usergroup' );
my $news   = $DB->getNode( 'News',       'usergroup' );
plan skip_all => 'missing dev fixtures' unless $root && $dev && $edev && $cdev && $news;

my $stamp = $$ . time;
my ( @nodes, @weblogs );

sub plant {
    my ( $type, $title, $text, %extra ) = @_;
    my $id = $DB->insertNode( "$title $stamp", $type, $root, { doctext => "<p>$text $stamp</p>", %extra }, 1 );
    push @nodes, $id;
    return $id;
}
my $open   = plant( 'document',      'Weblog open',   'Opentext' );
my $closed = plant( 'collaboration', 'Weblog closed', 'Closedtext', public => 0 );
my $closed_too = plant( 'collaboration', 'Weblog closed again', 'Closedtext', public => 0 );
my $open_too   = plant( 'document',      'Weblog open again',   'Opentext' );
ok( $open && $closed && $closed_too && $open_too, 'planted a document and two private collaborations' );

for my $group ( $edev, $cdev, $news ) {
    for my $id ( $closed, $open ) {    # open last, so it's the newest entry
        $DB->sqlInsert( 'weblog', { weblog_id => $group->{node_id}, to_node => $id, linkedby_user => $root->{node_id}, -linkedtime => 'NOW()' } );
        push @weblogs, [ $group->{node_id}, $id ];
    }
}

sub cookie_for {
    my ($user) = @_;
    return $user ? ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$user->{title}|$user->{passwd}") ) : ();
}
sub get_as {
    my ( $user, $path ) = @_;
    return $test->request( HTTP::Request::Common::GET( $path, cookie_for($user) ) )->content;
}
sub shows {
    my ( $body, $what ) = @_;
    return index( $body, "$what $stamp" ) >= 0;
}

my $edev_id = $edev->{node_id};
my @surfaces = (
    [ 'News for Noders',          undef, '/api/news_for_noders',                          'Opentext',  'Closedtext' ],
    [ 'the weblog API',           $dev,  "/api/weblog/$edev_id?limit=20",                 'Opentext',  'Closedtext' ],
    [ 'the usergroup page',       undef, "/node/$edev_id",                                'Opentext',  'Closedtext' ],
    [ 'Clientdev Home',           $dev,  '/title/Clientdev%20Home',                       'Opentext',  'Closedtext' ],
    [ 'News Archives',            $dev,  "/api/news_archives?view_weblog=$edev_id",       'Weblog open', 'Weblog closed' ],
    [ 'Usergroup Picks',          $dev,  "/title/Usergroup%20Picks?view_weblog=$edev_id", 'Weblog open', 'Weblog closed' ],
    [ 'the usergroup writeups nodelet', $dev, "/api/usergroups/$edev_id/writeups",        'Weblog open', 'Weblog closed' ],
);
for my $s (@surfaces) {
    my ( $name, $viewer, $path, $listed, $unlisted ) = @$s;
    subtest $name => sub {
        my $body = get_as( $viewer, $path );
        ok( shows( $body, $listed ), 'lists the entry the viewer can read' );
        ok( !shows( $body, $unlisted ), 'and leaves out the one they cannot' );
        ok( shows( get_as( $root, $path ), $unlisted ), 'which an admin sees' );
    };
}

subtest 'adding an entry' => sub {
    my $post = sub {
        my ($to) = @_;
        my $res = $test->request( HTTP::Request::Common::POST(
            "/api/weblog/$edev_id", cookie_for($dev),
            'Content-Type' => 'application/json', Content => encode_json( { to_node => $to } ) ) );
        return eval { decode_json( $res->content ) } || {};
    };
    my $listed = sub { $DB->sqlSelect( 'COUNT(*)', 'weblog', "weblog_id=$edev_id AND to_node=$_[0] AND removedby_user=0" ) || 0 };

    ok( !$post->($closed_too)->{success}, 'a member cannot add a node they cannot read' );
    is( $listed->($closed_too), 0, 'and it is not on the weblog' );
    push @weblogs, [ $edev_id, $closed_too ];

    ok( $post->($open_too)->{success}, 'a member adds a document' );
    is( $listed->($open_too), 1, 'which is on the weblog' );
    push @weblogs, [ $edev_id, $open_too ];
};

END {
    for my $w (@weblogs) { $DB->sqlDelete( 'weblog', "weblog_id=$w->[0] AND to_node=$w->[1]" ) }
    for my $id (@nodes) {
        my $n = $DB->getNodeById( $id, 'force' );
        $DB->nukeNode( $n, -1, 1, 1 ) if $n;
    }
}

done_testing();
