#!/usr/bin/perl
# Publishing a draft and creating a category, through the real API routes, honour an account's
# Node Forbiddance and writeup suspension. Everything here is planted and removed by the test.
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
my $thing   = $DB->getNode( 'thing', 'writeuptype' );
my $private = $DB->getNode( 'private', 'publication_status' );
my $wu_sus  = $DB->getNode( 'writeup', 'sustype' );
my $chat_sus = $DB->getNode( 'chat', 'sustype' );
plan skip_all => 'missing seed nodes' unless $thing && $private && $wu_sus && $chat_sus;

my $stamp  = "pubchk $$ " . time();
# Level 2+, so creating a category is open to them (#4872)
my $writer = TestSeed::make_user( $DB, $APP, label => 'pub-writer', password => 'blah',
    experience => 50000, numwriteups => 100 );
ok( $writer, 'a writer' );
my $wid = $writer->{node_id};

my @planted;
END {
    if ($DB) {
        $DB->sqlDelete( 'nodelock',   "nodelock_node=$wid" ) if $wid;
        $DB->sqlDelete( 'suspension', "suspension_user=$wid" ) if $wid;
        for my $id ( reverse @planted ) {
            my $n = $DB->getNodeById( $id, 'force' ) or next;
            $DB->nukeNode( $n, -1, 1, 1 );
        }
        TestSeed::cleanup($DB);
    }
}

my $e2node = $DB->insertNode( "$stamp e2node", 'e2node', $root, {}, 1 );
push @planted, $e2node;
my $draft = $DB->insertNode( "$stamp draft", 'draft', $writer,
    { doctext => 'A draft about publishing.', publication_status => $private->{node_id} }, 1 );
push @planted, $draft;
ok( $e2node && $draft, 'an e2node and a draft' );

my $row    = $DB->getNodeById( $wid, 'force' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");

sub post {
    my ( $path, $body ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        $path, Cookie => $cookie, 'Content-Type' => 'application/json', Content => encode_json($body) ) );
    return eval { decode_json( $res->content ) } || {};
}
sub publish { post( "/api/drafts/$draft/publish", { parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id} } ) }
sub type_of { scalar $DB->{dbh}->selectrow_array(
    'SELECT t.title FROM node n JOIN node t ON t.node_id = n.type_nodetype WHERE n.node_id = ?', {}, $_[0] ) }
sub category_exists { scalar $DB->{dbh}->selectrow_array(
    'SELECT COUNT(*) FROM node n JOIN node t ON t.node_id = n.type_nodetype WHERE t.title = ? AND n.title = ?',
    {}, 'category', $_[0] ) }
sub forbid   { $DB->sqlInsert( 'nodelock', { nodelock_node => $wid, nodelock_user => $root->{node_id}, nodelock_reason => 'test' } ) }
sub unforbid { $DB->sqlDelete( 'nodelock', "nodelock_node=$wid" ) }
sub suspend  { $DB->sqlInsert( 'suspension', { suspension_user => $wid, suspendedby_user => $root->{node_id}, suspension_sustype => $_[0]{node_id} } ) }
sub unsuspend { $DB->sqlDelete( 'suspension', "suspension_user=$wid" ) }

# On Node Forbiddance
forbid();
my $r = publish();
ok( !$r->{success}, 'a writer on Node Forbiddance cannot publish' ) or diag explain $r;
is( $r->{error}, 'publish_not_allowed', 'and is told why' );
is( type_of($draft), 'draft', 'the draft stays a draft' );

my $cat = "$stamp category one";
$r = post( '/api/category/create', { title => $cat } );
ok( !$r->{success}, 'nor create a category' ) or diag explain $r;
ok( !category_exists($cat), 'no category is made' );
push @planted, $r->{node_id} if $r->{node_id};
unforbid();

# Suspended from writeups
suspend($wu_sus);
$r = publish();
ok( !$r->{success}, 'a writer suspended from writeups cannot publish' ) or diag explain $r;
is( type_of($draft), 'draft', 'the draft stays a draft' );
unsuspend();

# Other suspensions don't stop publishing or category creation
suspend($chat_sus);
$cat = "$stamp category two";
$r = post( '/api/category/create', { title => $cat } );
ok( $r->{success}, 'a writer can create a category' ) or diag explain $r;
push @planted, $r->{node_id} if $r->{node_id};
ok( category_exists($cat), 'and it is made' );

$r = publish();
ok( $r->{success}, 'and publish their draft' ) or diag explain $r;
is( type_of($draft), 'writeup', 'which is now a writeup' );
unsuspend();

done_testing();
