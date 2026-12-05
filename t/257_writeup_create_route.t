#!/usr/bin/perl
# Writeups are made by publishing a draft. The writeups API's inherited create route makes nothing.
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

my $member = $DB->getNode( 'normaluser14', 'user' );
my $root   = $DB->getNode( 'root', 'user' );
plan skip_all => 'missing test users' unless $member && $root;

# An e2node of our own to file under
my $title  = "writeup create route check $$ " . time;
my $e2node = $DB->insertNode( $title, 'e2node', $root, {}, 1 );
ok( $e2node, 'an e2node to file under' );

sub writeups_under {
    return $DB->sqlSelect( 'COUNT(*)', 'writeup', "parent_e2node = $e2node" ) || 0;
}

my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$member->{title}|$member->{passwd}");
my $res = $test->request( HTTP::Request::Common::POST(
    '/api/writeups/create',
    Cookie         => $cookie,
    'Content-Type' => 'application/json',
    Content        => encode_json( { title => $title, writeuptype => 'thing', doctext => '<p>text</p>' } ),
) );
isnt( $res->code, 200, 'the create route does not succeed' );
is( writeups_under(), 0, 'and no writeup is made' );

END {
    if ($e2node) {
        for my $wu ( @{ $DB->{dbh}->selectcol_arrayref( 'SELECT writeup_id FROM writeup WHERE parent_e2node = ?', {}, $e2node ) || [] } ) {
            my $n = $DB->getNodeById( $wu, 'force' );
            $DB->nukeNode( $n, -1, 1, 1 ) if $n;
        }
        my $n = $DB->getNodeById( $e2node, 'force' );
        $DB->nukeNode( $n, -1, 1, 1 ) if $n;
    }
}

done_testing();
