#!/usr/bin/perl -w
#
# What a vote does beyond reputation (#4865): the author's XP, the voter's chance at a GP and the
# writeup's stored vote total.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Application;
use Everything::API::vote;
use TestSeed;

initEverything('development-docker');

{
    package VoteRequest;
    sub new { my ( $class, $user, $weight ) = @_; return bless { user => $user, weight => $weight }, $class; }
    sub user          { return $_[0]{user}; }
    sub JSON_POSTDATA { return { weight => $_[0]{weight} }; }
}

my $api    = Everything::API::vote->new;
my $author = TestSeed::make_user( $DB, $APP, label => 'vr-author', experience => 1000, GP => 10, votesleft => 5 );
my $voter  = TestSeed::make_user( $DB, $APP, label => 'vr-voter', experience => 1000, GP => 10, votesleft => 50 );
my ( $author_id, $voter_id ) = ( $author->{node_id}, $voter->{node_id} );

# Setup only: no writeup-creation side effects wanted
my $title  = "Vote rewards $$ " . time;
my $e2node = $DB->insertNode( $title, 'e2node', $author, {}, 1 );
my @writeups;
my $new_writeup = sub {
    my $n = @writeups + 1;
    push @writeups, $DB->insertNode( "$title $n", 'writeup', $author, { parent_e2node => $e2node, doctext => 'x' }, 1 );
    return $writeups[-1];
};

my $col = sub { my ( $column, $id ) = @_; return scalar $DB->sqlSelect( $column, 'user', "user_id=$id" ); };
my $total = sub { my ($id) = @_; return scalar $DB->sqlSelect( 'totalvotes', 'node', "node_id=$id" ); };

# The real user object, so the spend lock and the fresh read of the voter apply as on the site
my $vote = sub {
    my ( $writeup_id, $weight, $who ) = @_;
    return $api->cast_vote( VoteRequest->new( $APP->node_by_id( $who || $voter_id ), $weight ), $writeup_id )->[1];
};

my $chance = 0;
{
    no warnings qw(redefine once);
    *Everything::Node::writeup::vote_gp_chance_for_real = \&Everything::Node::writeup::vote_gp_chance
        if Everything::Node::writeup->can('vote_gp_chance');
    *Everything::Node::writeup::vote_gp_chance = sub { return $chance };
}

subtest "the author's XP follows the vote" => sub {
    my $w = $new_writeup->();
    my @steps = (
        [ 1,  1001, 'an upvote gives 1 XP' ],
        [ 1,  1001, 'the same vote again gives nothing' ],
        [ -1, 1000, 'changing it to a downvote takes the XP back' ],
        [ 1,  1001, 'changing it back gives it again' ],
    );
    for my $step (@steps) {
        my ( $weight, $xp, $name ) = @$step;
        $vote->( $w, $weight );
        is( $col->( 'experience', $author_id ), $xp, $name );
    }

    my $w2 = $new_writeup->();
    $vote->( $w2, -1 );
    is( $col->( 'experience', $author_id ), 1001, 'a downvote takes nothing' );
    $vote->( $w2, 1 );
    is( $col->( 'experience', $author_id ), 1002, 'changing a downvote to an upvote gives 1 XP' );

    is( $APP->node_by_id($author_id)->experience, 1002, 'the author sees the new XP' );
    is( $col->( 'experience', $voter_id ), 1000, "the voter's XP doesn't change" );
};

subtest 'the stored vote total' => sub {
    my $w     = $new_writeup->();
    my $other = TestSeed::make_user( $DB, $APP, label => 'vr-voter2', votesleft => 5, experience => 1000 );
    $vote->( $w, 1 );
    is( $total->($w), 1, 'counts a vote' );
    $vote->( $w, -1 );
    is( $total->($w), 1, 'a changed vote is still one vote' );
    my $r = $vote->( $w, 1, $other->{node_id} );
    is( $total->($w), 2, "counts another member's vote" );
    is( $r->{reputation}, 0, 'with one up and one down, the reputation is 0' );
    is( $APP->node_by_id($w)->NODEDATA->{totalvotes}, 2, 'the writeup shows the new total' );
};

subtest "the voter's chance at a GP" => sub {
    my $w = $new_writeup->();
    my ( $gp, $votes ) = ( $col->( 'GP', $voter_id ), $col->( 'votesleft', $voter_id ) );

    $chance = 1;
    my $r = $vote->( $w, -1 );
    is( $col->( 'GP', $voter_id ), $gp + 1, 'a new vote can earn 1 GP, up or down' );
    is( $col->( 'votesleft', $voter_id ), $votes - 1, '... and still uses a vote' );
    is( $r->{votes_remaining}, $votes - 1, '... and says how many are left' );
    $vote->( $w, 1 );
    is( $col->( 'GP', $voter_id ), $gp + 1, 'changing a vote earns nothing' );
    is( $col->( 'votesleft', $voter_id ), $votes - 1, '... and uses no vote' );
    my $seen = $APP->node_by_id($voter_id)->NODEDATA;
    is_deeply( [ @$seen{qw(GP votesleft)} ], [ $gp + 1, $votes - 1 ], 'the voter sees both balances' );

    $chance = 0;
    $vote->( $new_writeup->(), 1 );
    is( $col->( 'GP', $voter_id ), $gp + 1, 'a vote that misses the roll earns nothing' );

    my $opted_out = TestSeed::make_user( $DB, $APP, label => 'vr-nogp', votesleft => 5, GP => 10, experience => 1000 );
    Everything::setVars( $opted_out, { GPoptout => 1 } );
    $DB->updateNode( $opted_out, -1 );
    $chance = 1;
    my $xp = $col->( 'experience', $author_id );
    $vote->( $w, 1, $opted_out->{node_id} );
    is( $col->( 'GP', $opted_out->{node_id} ), 10, 'a member who opted out of GP gets none' );
    is( $col->( 'experience', $author_id ), $xp + 1, '... and the author still gets the XP' );
    $chance = 0;
};

subtest "rewards change nothing else on either account" => sub {
    my $w        = $new_writeup->();
    my $memorial = '2001-02-03 04:05:06';
    $DB->getNodeById($author_id);    # this worker has a copy of the author, then their row moves on
    $DB->sqlUpdate( 'user', { GP => 77, votesleft => 3, lasttime => $memorial }, "user_id=$author_id" );
    $DB->sqlUpdate( 'user', { lasttime => $memorial }, "user_id=$voter_id" );
    my $xp = $col->( 'experience', $author_id );

    $chance = 1;
    $vote->( $w, 1 );
    $chance = 0;
    is( $col->( 'experience', $author_id ), $xp + 1, 'the author gets the XP' );
    is( $col->( 'GP',         $author_id ), 77,      "the author's GP is as they left it" );
    is( $col->( 'votesleft',  $author_id ), 3,       '... and their votes' );
    is( $col->( 'lasttime',   $_ ), $memorial, 'last seen is unchanged' ) for ( $author_id, $voter_id );
};

subtest 'writeups with no account to reward' => sub {
    my $guest    = $Everything::CONF->guest_user;
    my $guest_xp = $col->( 'experience', $guest );
    for my $owner ( $guest, 2_000_000_277 ) {
        my $w = $new_writeup->();
        $DB->sqlUpdate( 'node', { author_user => $owner }, "node_id=$w" );
        $DB->getCache->removeNode( $DB->getNodeById($w) );
        my $r = eval { $vote->( $w, 1 ) };
        is( $r && $r->{success}, 1, "the vote counts (author $owner)" ) or diag $@;
        is( $total->($w), 1, '... and the total too' );
    }
    is( $col->( 'experience', $guest ), $guest_xp, 'Guest User gets no XP' );
};

subtest 'the chance comes from the vote settings' => sub {
    my $real = Everything::Node::writeup->can('vote_gp_chance_for_real');
    ok( $real, 'there is a setting reader' ) or return;
    my $setting = Everything::getVars( $DB->getNode( 'vote settings', 'setting' ) )->{voterExpChance};
    cmp_ok( $real->('Everything::Node::writeup'), '==', $setting, 'voterExpChance' );
};

$DB->sqlDelete( 'vote', 'vote_id IN (' . join( ',', @writeups ) . ')' );
for my $id ( @writeups, $e2node ) {
    my $n = $DB->getNodeById( $id, 'force' ) or next;
    $DB->nukeNode( $n, -1, 1, 1 );
}
TestSeed::cleanup($DB);

done_testing();
