#!/usr/bin/perl
# A writeup published from a draft, through the real /api/drafts/:id/publish route, is dated when it
# is published. Everything here is planted and removed by the test.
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
plan skip_all => 'missing seed nodes' unless $thing && $private;

my $stamp  = "pubtime $$ " . time();
my $writer = TestSeed::make_user( $DB, $APP, label => 'pubtime-writer', password => 'blah' );
ok( $writer, 'a writer' );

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

my $row    = $DB->getNodeById( $writer->{node_id}, 'force' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");

sub seconds_from_now {
    my ($id) = @_;
    return scalar $DB->{dbh}->selectrow_array(
        'SELECT ABS(TIMESTAMPDIFF(SECOND, publishtime, NOW())) FROM writeup WHERE writeup_id = ?', {}, $id );
}

my $n = 0;
for my $sent ( undef, '2099-01-01 00:00:00', '1999-08-01 00:00:00' ) {
    $n++;
    my $e2node = $DB->insertNode( "$stamp e2node $n", 'e2node', $root, {}, 1 );
    my $draft  = $DB->insertNode( "$stamp draft $n", 'draft', $writer,
        { doctext => "Draft $n.", publication_status => $private->{node_id} }, 1 );
    push @planted, $e2node, $draft;

    my $body = { parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id} };
    $body->{publishtime} = $sent if defined $sent;
    my $res = $test->request( HTTP::Request::Common::POST(
        "/api/drafts/$draft/publish", Cookie => $cookie, 'Content-Type' => 'application/json',
        Content => encode_json($body) ) );
    my $r = eval { decode_json( $res->content ) } || {};
    my $label = defined $sent ? "with publishtime $sent in the request" : 'with no publishtime';

    ok( $r->{success}, "publishing $label works" ) or diag explain $r;
    my $off = seconds_from_now($draft);
    ok( defined $off && $off < 120, '  and the writeup is dated now' ) or diag "off by " . ( $off // 'undef' ) . 's';
}

done_testing();
