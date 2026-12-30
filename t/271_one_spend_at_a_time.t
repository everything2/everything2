#!/usr/bin/perl
# Spending from a member's own balances adds up when the member sends several requests at
# once: each C! or gift draws on what the previous one left. Against the running app, with
# requests in parallel. Users and writeups here are planted.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use HTTP::Tiny;
use File::Temp qw(tempdir);
use POSIX ();
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

initEverything 'everything';

my $BASE = 'http://localhost';
my $up = HTTP::Tiny->new( timeout => 10 )->get("$BASE/api/pagestate");
plan skip_all => 'the app is not answering on localhost' unless $up->{status} && $up->{status} < 500;

my $BURST = 8;
my $member = TestSeed::make_user( $DB, $APP, label => 'sp-m', password => 'blah',
    experience => 1000000, numwriteups => 1000 );
my $author = TestSeed::make_user( $DB, $APP, label => 'sp-a' );
my @friends = map { TestSeed::make_user( $DB, $APP, label => "sp$_" ) } 1 .. $BURST;
ok( $member && $author && @friends == $BURST, 'a member, an author and some friends' );

my $A = $DB->getNodeById( $author->{node_id}, 'force' );
my $stamp = "sp $$ " . time();
my @writeups = map { $DB->insertNode( "$stamp $_", 'writeup', $A, { doctext => 'A writeup.' }, 1 ) } 1 .. $BURST;    # setup only
ok( ( grep { $_ } @writeups ) == $BURST, 'the author has writeups' );
END {
    if ($DB) {
        $DB->sqlDelete( 'coolwriteups', "cooledby_user=$member->{node_id}" ) if $member;
        for (@writeups) { my $n = $_ && $DB->getNodeById( $_, 'force' ); $DB->nukeNode( $n, -1, 1, 1 ) if $n }
        TestSeed::cleanup($DB);
    }
}

sub set_vars {
    my ( $user, %v ) = @_;
    my $u = $DB->getNodeById( $user->{node_id}, 'force' );
    my $vars = Everything::Settings->of($u);
    @$vars{ keys %v } = values %v;
    Everything::Settings->save( $u, $vars );
}
sub vars_of { return Everything::Settings->of( $DB->getNodeById( $_[0]->{node_id}, 'force' ) ) || {} }

my $row = $DB->getNodeById( $member->{node_id}, 'force' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");

# All the requests at once, one process each. Returns what the app answered, to show on a failure.
my $dir = tempdir( CLEANUP => 1 );
sub burst {
    my @requests = @_;
    unlink glob "$dir/*";
    my @pids;
    for my $r (@requests) {
        my $pid = fork;
        die "fork: $!" unless defined $pid;
        if ( !$pid ) {
            my $started = time;
            my $res = HTTP::Tiny->new( timeout => 30 )->request( 'POST', "$BASE$r->[0]",
                { headers => { Cookie => $cookie, 'Content-Type' => 'application/json' }, content => encode_json( $r->[1] ) } );
            if ( open my $fh, '>', "$dir/$$" ) {
                print {$fh} time - $started, "s HTTP $res->{status} ", substr( $res->{content} // '', 0, 200 );
                close $fh;
            }
            POSIX::_exit(0);    # skip END: the cleanup belongs to the parent
        }
        push @pids, $pid;
    }
    waitpid $_, 0 for @pids;
    return join "\n", map { open my $fh, '<', $_ or die "$_: $!"; local $/ = undef; scalar <$fh> } glob "$dir/*";
}

# C!s
set_vars( $member, cools => 2 );
my $xp_before = $DB->sqlSelect( 'experience', 'user', "user_id=$author->{node_id}" );
my $answers = burst( map { [ "/api/cool/writeup/$_", {} ] } @writeups );
my $awarded = $DB->sqlSelect( 'COUNT(*)', 'coolwriteups', "cooledby_user=$member->{node_id}" );
is( $awarded, 2, "a member with 2 C!s who C!s $BURST writeups at once awards 2" ) or diag($answers);
is( int( vars_of($member)->{cools} || 0 ), 0, '  and has none left' );
is( $DB->sqlSelect( 'experience', 'user', "user_id=$author->{node_id}" ) - $xp_before, 40,
    '  and the author gets the experience for each' );

# Gifts
set_vars( $member, easter_eggs => 1 );
$answers = burst( map { [ '/api/giftshop/giveegg', { recipient => $_->{title} } ] } @friends );
my $given = grep { ( vars_of($_)->{easter_eggs} || 0 ) > 0 } @friends;
is( $given, 1, "a member with 1 egg who gives it to $BURST friends at once gives 1" ) or diag($answers);
is( int( vars_of($member)->{easter_eggs} || 0 ), 0, '  and has none left' );

done_testing();
