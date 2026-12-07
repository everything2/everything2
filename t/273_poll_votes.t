#!/usr/bin/perl
# Poll votes: one per member, cast by signed-in members, and the poll's tally is the count
# of votes cast, including when several arrive at once. The poll and members are planted;
# the parallel parts go through the running app.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use HTTP::Tiny;
use POSIX ();
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::API::poll;
use MockRequest;
use TestSeed;

initEverything 'everything';

my $BASE = 'http://localhost';
my $up = HTTP::Tiny->new( timeout => 10 )->get("$BASE/api/pagestate");
plan skip_all => 'the app is not answering on localhost' unless $up->{status} && $up->{status} < 500;

my $N = 6;
my @members = map { TestSeed::make_user( $DB, $APP, label => "pv$_", password => 'blah' ) } 1 .. $N;
ok( @members == $N, 'some members' );

my $root = $DB->getNode( 'root', 'user' );
my $poll_id = $DB->insertNode( "pv $$ " . time(), 'e2poll', $root,
    { question => 'Which?', doctext => "one\ntwo\nthree", poll_status => 'open', poll_author => $root->{node_id},
      e2poll_results => '0,0,0', totalvotes => 0, multiple => 0 }, 1 );    # setup only
ok( $poll_id, 'an open poll' );
END {
    if ($DB) {
        if ($poll_id) {
            $DB->sqlDelete( 'pollvote', "pollvote_id=$poll_id" );
            my $n = $DB->getNodeById( $poll_id, 'force' );
            $DB->nukeNode( $n, -1, 1, 1 ) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

my $api = Everything::API::poll->new;
sub votes_cast { return $DB->sqlSelect( 'COUNT(*)', 'pollvote', "pollvote_id=$poll_id" ) }
sub tally {
    my $p = $DB->sqlSelectHashref( 'totalvotes, e2poll_results', 'e2poll', "e2poll_id=$poll_id" );
    my $sum = 0;
    $sum += $_ for split /,/, ( $p->{e2poll_results} // '' );
    return ( $p->{totalvotes}, $sum );
}
sub vote_as {
    my ( $req, $choice ) = @_;
    $req->set_postdata( { poll_id => $poll_id, choice => $choice } );
    return $api->submit_vote($req)->[1];
}

subtest 'Guest User' => sub {
    my $guest = MockRequest->new( node_id => $Everything::CONF->guest_user, is_guest_flag => 1, request_method => 'POST' );
    my $r = vote_as( $guest, 0 );
    ok( !$r->{success}, 'a signed-out visitor does not vote' );
    is( votes_cast(), 0, '  and no vote is recorded' );
    is_deeply( [ tally() ], [ 0, 0 ], '  and the tally is unchanged' );
};

subtest 'one vote per member' => sub {
    my $m = $members[0];
    my $req = sub {
        MockRequest->new( node_id => $m->{node_id}, title => $m->{title},
            nodedata => $DB->getNodeById( $m->{node_id}, 'force' ), request_method => 'POST' );
    };
    my $r = vote_as( $req->(), 1 );
    ok( $r->{success}, 'a member votes' ) or diag( $r->{error} );
    is( $r->{poll}{totalvotes}, 1, '  and sees the new total' );
    $r = vote_as( $req->(), 2 );
    ok( !$r->{success}, 'a second vote is not taken' );
    is( votes_cast(), 1, '  one vote recorded' );
    is_deeply( [ tally() ], [ 1, 1 ], '  and counted once' );
};

# All the requests at once, one process each
sub burst {
    my @requests = @_;
    my @pids;
    for my $r (@requests) {
        my ( $member, $choice ) = @$r;
        my $row = $DB->getNodeById( $member->{node_id}, 'force' );
        my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
        my $pid = fork;
        die "fork: $!" unless defined $pid;
        if ( !$pid ) {
            HTTP::Tiny->new( timeout => 30 )->request( 'POST', "$BASE/api/poll/vote",
                { headers => { Cookie => $cookie, 'Content-Type' => 'application/json' },
                  content => encode_json( { poll_id => $poll_id, choice => $choice } ) } );
            POSIX::_exit(0);    # skip END: the cleanup belongs to the parent
        }
        push @pids, $pid;
    }
    waitpid $_, 0 for @pids;
}

subtest 'votes arriving together' => sub {
    burst( map { [ $members[1], $_ % 3 ] } 1 .. $N );
    is( votes_cast(), 2, 'a member who votes several times at once votes once' );
    is_deeply( [ tally() ], [ 2, 2 ], '  and the tally counts it once' );

    burst( map { [ $_, 0 ] } @members[ 2 .. $N - 1 ] );
    my $cast = votes_cast();
    is( $cast, $N, 'members voting at the same moment each get a vote' );
    is_deeply( [ tally() ], [ $cast, $cast ], '  and the tally counts every one' );
};

done_testing();
