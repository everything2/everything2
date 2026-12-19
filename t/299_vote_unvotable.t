#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 299_vote_unvotable.t
#
# Some writeups take no votes: Webster definitions, and writeups marked
# prevent_vote (on the writeup or on its e2node). A member voting through the
# app (app.psgi) is refused on those with nothing spent or earned, and the
# writeup data tells React to show no vote buttons. A member whose voting is
# suspended can't vote. Changing a vote keeps its first votetime and records
# revotetime.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $APP = $Everything::APP;

my $author = TestSeed::make_user($DB, $APP, label => 'vu-a', experience => 100);
my $voter  = TestSeed::make_user($DB, $APP, label => 'vu-v', password => 'pw', votesleft => 10, GP => 0);
ok($author && $voter, 'an author and a voter with 10 votes');
my ($aid, $vid) = ($author->{node_id}, $voter->{node_id});

my $root       = $DB->getNode('root', 'user');
my $definition = $DB->getNode('definition', 'writeuptype');
my $thing      = $DB->getNode('thing', 'writeuptype');
ok($definition && $thing, 'definition and thing writeuptypes exist');

my (@e2nodes, @writeups);
my $stamp = "$$-" . time();
my $make_e2node = sub {
    my ($title) = @_;
    my $id = $DB->insertNode("$title $stamp", 'e2node', $author, { title => "$title $stamp" });
    push @e2nodes, $id;
    return $id;
};
my $make_writeup = sub {
    my ($e2node_id, $type) = @_;
    my $e2 = $DB->getNodeById($e2node_id);
    my $id = $DB->insertNode($e2->{title}, 'writeup', $author,
        { parent_e2node => $e2node_id, doctext => 'A writeup for the vote test.', wrtype_writeuptype => $type->{node_id} });
    push @writeups, $id;
    return $id;
};

my $open_node = $make_e2node->('VoteTest open');
my $plain     = $make_writeup->($open_node, $thing);
my $plain2    = $make_writeup->($open_node, $thing);
my $webster   = $make_writeup->($open_node, $definition);
my $marked    = $make_writeup->($open_node, $thing);
$APP->setParameter($marked, $root, 'prevent_vote', 1);

my $closed_node = $make_e2node->('VoteTest closed');
my $in_closed   = $make_writeup->($closed_node, $thing);
$APP->setParameter($closed_node, $root, 'prevent_vote', 1);

ok($plain && $plain2 && $webster && $marked && $in_closed, 'test writeups created');

# Always clean up, even if a test dies part way
END {
    if ($DB) {
        $DB->sqlDelete('vote', 'vote_id IN (' . join(',', map { int } @writeups) . ')') if @writeups;
        $DB->sqlDelete('suspension', "suspension_user=$vid") if $vid;
        for my $id (@writeups, @e2nodes) {
            $DB->sqlDelete('nodeparam', "node_id=$id");
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 0, 1) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

my $cookie = sub {
    my $u = $DB->getNodeById($vid, 'force');
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
};
my $vote = sub {
    my ($wu, $weight) = @_;
    my $res = $test->request(HTTP::Request::Common::POST("/api/vote/writeup/$wu",
        Cookie => $cookie->(), 'Content-Type' => 'application/json', Content => encode_json({ weight => $weight })));
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
};
my $writeup_data = sub {
    my ($wu) = @_;
    my $res = $test->request(HTTP::Request::Common::GET("/api/nodes/$wu", Cookie => $cookie->()));
    return eval { decode_json($res->content) } || {};
};
my $votes_left = sub { $DB->sqlSelect('votesleft', 'user', "user_id=$vid") };
my $author_xp  = sub { $DB->sqlSelect('experience', 'user', "user_id=$aid") };
my $vote_row   = sub { $DB->sqlSelectHashref('*', 'vote', "voter_user=$vid AND vote_id=" . int($_[0])) };

subtest 'unvotable writeups refuse the vote and spend nothing' => sub {
    for my $case ([$webster, 'a Webster definition'], [$marked, 'a writeup marked prevent_vote'],
                  [$in_closed, 'a writeup in an e2node marked prevent_vote']) {
        my ($wu, $what) = @$case;
        my ($left, $xp) = ($votes_left->(), $author_xp->());
        my $r = $vote->($wu, 1);
        ok(!$r->{success}, "upvoting $what is refused");
        like($r->{error} // '', qr/can't be voted on/, '... with a reason');
        ok(!$vote_row->($wu), '... no vote is recorded');
        is($votes_left->(), $left, '... no vote is spent');
        is($author_xp->(), $xp, '... the author gains no XP');
        is($DB->sqlSelect('totalvotes', 'node', "node_id=$wu") || 0, 0, '... the vote total is unchanged');
    }
};

subtest 'the writeup data hides the vote buttons only where voting is off' => sub {
    ok($writeup_data->($webster)->{unvotable},   'a Webster definition is marked unvotable');
    ok($writeup_data->($marked)->{unvotable},    'a prevent_vote writeup is marked unvotable');
    ok($writeup_data->($in_closed)->{unvotable}, 'a writeup in a prevent_vote e2node is marked unvotable');
    my $open = $writeup_data->($plain);
    is($open->{node_id}, $plain, 'an ordinary writeup loads');
    ok(!$open->{unvotable}, '... and is not marked unvotable');
};

subtest 'an ordinary writeup still takes a vote, and changing it keeps its history' => sub {
    my ($left, $xp) = ($votes_left->(), $author_xp->());
    my $r = $vote->($plain, 1);
    ok($r->{success}, 'upvoting an ordinary writeup succeeds') or diag explain $r;
    is($votes_left->(), $left - 1, '... one vote is spent');
    is($author_xp->(), $xp + 1, '... the author gains 1 XP');

    $DB->sqlUpdate('vote', { votetime => '2026-01-02 03:04:05', revotetime => undef }, "voter_user=$vid AND vote_id=$plain");
    $r = $vote->($plain, -1);
    ok($r->{success}, 'changing the vote to a downvote succeeds') or diag explain $r;
    my $row = $vote_row->($plain);
    is($row->{weight}, -1, '... the vote is now a downvote');
    is($row->{votetime}, '2026-01-02 03:04:05', '... it keeps the time it was first cast');
    ok($row->{revotetime}, '... and records when it changed');
    is($votes_left->(), $left - 1, '... changing a vote spends no extra vote');
    is($author_xp->(), $xp, '... the author loses the upvote XP');
};

subtest 'a member whose voting is suspended cannot vote' => sub {
    my $sustype = $DB->getNode('vote', 'sustype');
    ok($sustype, 'the vote suspension type exists');
    $DB->sqlInsert('suspension', { suspension_user => $vid, suspendedby_user => $root->{node_id},
        suspension_sustype => $sustype->{node_id} });
    my $left = $votes_left->();
    my $r = $vote->($plain2, 1);
    ok(!$r->{success}, 'voting is refused');
    like($r->{error} // '', qr/suspended/, '... because voting is suspended');
    ok(!$vote_row->($plain2), '... no vote is recorded');
    is($votes_left->(), $left, '... no vote is spent');
    $DB->sqlDelete('suspension', "suspension_user=$vid");

    my $ok = $vote->($plain2, 1);
    ok($ok->{success}, 'once the suspension is lifted the vote goes through') or diag explain $ok;
};

done_testing();
