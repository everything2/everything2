#!/usr/bin/perl
# Links that members enter on podcasts, recordings and e2clients are kept as web (or
# site-relative) addresses, so whatever is stored works as a link for whoever follows it.
# Podcast, recording and client here are planted, authored by a planted member.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;
use Everything::API;
use Everything::API::podcasts;
use Everything::API::recordings;
use Everything::API::e2clients;
use MockRequest;
use TestSeed;

initEverything 'everything';

my $member = TestSeed::make_user( $DB, $APP, label => 'lk' );
ok( $member, 'a member' );

my $stamp = "lk $$ " . time();
my $start = 'https://example.com/start';
my %node;    # setup only: created as root (members can't create these types), then handed to the member
my $root = $DB->getNode( 'root', 'user' );
$node{podcast} = $DB->insertNode( "$stamp pod", 'podcast', $root, { link => $start }, 1 );
$node{recording} = $DB->insertNode( "$stamp rec", 'recording', $root, { link => $start, appears_in => $node{podcast} }, 1 );
$node{e2client} = $DB->insertNode( "$stamp cli", 'e2client', $root, { homeurl => $start, dlurl => $start }, 1 );
for ( grep { $_ } values %node ) {
    my $n = $DB->getNodeById( $_, 'force' );
    $n->{author_user} = $member->{node_id};
    $DB->updateNode( $n, -1 );
}
ok( ( grep { $_ } values %node ) == 3, 'the member has a podcast, a recording and a client' );
END {
    if ($DB) {
        for ( grep { $_ } values %node ) { my $n = $DB->getNodeById( $_, 'force' ); $DB->nukeNode( $n, -1, 1, 1 ) if $n }
        TestSeed::cleanup($DB);
    }
}

my %api = (
    podcast   => Everything::API::podcasts->new,
    recording => Everything::API::recordings->new,
    e2client  => Everything::API::e2clients->new,
);
my @fields = ( [ podcast => 'link' ], [ recording => 'link' ], [ e2client => 'homeurl' ], [ e2client => 'dlurl' ] );

sub save {
    my ( $type, $field, $value ) = @_;
    my $req = MockRequest->new(
        node_id        => $member->{node_id},
        title          => $member->{title},
        nodedata       => $DB->getNodeById( $member->{node_id}, 'force' ),
        request_method => 'POST',
        postdata       => { $field => $value },
    );
    return $api{$type}->update( $req, $node{$type} )->[1];
}

sub stored {
    my ( $type, $field ) = @_;
    return $DB->sqlSelect( $field, $type, "${type}_id=$node{$type}" );
}

my @kept = (
    [ 'https://example.com/show.mp3', 'https://example.com/show.mp3' ],
    [ 'http://example.com/old',       'http://example.com/old' ],
    [ '  https://example.com/pad  ',  'https://example.com/pad' ],
    [ 'irc://irc.example.net/e2',     'irc://irc.example.net/e2' ],
    [ '/audio/show.mp3',              '/audio/show.mp3' ],
    [ 'none',                         'none' ],
    [ '',                             '' ],
);
my @refused = ( "javascript:void(0)", "JavaScript:void(0)", "java\tscript:void(0)", "data:text/html,hi",
    "vbscript:x", "\x01javascript:void(0)" );

for my $f (@fields) {
    my ( $type, $field ) = @$f;
    subtest "$type $field" => sub {
        for my $k (@kept) {
            my ( $in, $out ) = @$k;
            my $r = save( $type, $field, $in );
            ok( $r->{success}, "saves '$in'" ) or diag( $r->{error} );
            is( stored( $type, $field ), $out, '  and stores it' );
        }
        save( $type, $field, $start );
        for my $in (@refused) {
            my $r = save( $type, $field, $in );
            ok( !$r->{success} && $r->{error}, 'refuses a link that is not a web address' );
            is( stored( $type, $field ), $start, '  and keeps the link it had' );
        }
    };
}

subtest 'link_url' => sub {
    my $api = Everything::API->new;
    is( $api->link_url(undef), '', 'nothing is no link' );
    is( scalar $api->link_url( ['x'] ), undef, 'a list is not a link' );
    is( $api->link_url('HTTPS://Example.com'), 'HTTPS://Example.com', 'any case of a web scheme' );
    is( $api->link_url('ftp://example.com/f.zip'), 'ftp://example.com/f.zip', 'ftp' );
    is( scalar $api->link_url('mailto:x@example.com'), undef, 'other schemes are not' );
};

done_testing();
