#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 312_e2node_housekeeping.t
#
# Small e2node rules lost in the ports:
#   - moving writeups puts them in order in their new e2node (#4944);
#   - softlinks: 24 for guests, 48 for members, 64 for editors, none on a
#     maintenance node (#4947);
#   - node_forwards can be made and edited, and a target typed as a title is
#     stored as its id (#4943).
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use TestSeed;
use TestRoute;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => "app.psgi unavailable";
my $APP   = $Everything::APP;
my $root  = $DB->getNode('root', 'user');

my $editor = $DB->getNode('genericeditor', 'user');
my ($thing, $lede) = map { $DB->getNode($_, 'writeuptype') } qw(thing lede);
plan skip_all => 'missing seed nodes' unless $editor && $thing && $lede;
my @writer = map { TestSeed::make_user($DB, $APP, label => "hk-$_", password => 'blah') } 1 .. 4;

my $stamp = "Housekeeping $$ " . time();
my @nodes;
my $make = sub { my ($title, $type, $author, $data) = @_; my $id = $DB->insertNode("$stamp $title", $type, $author, $data || {}, 1); push @nodes, $id; return $id };
END {
    if ($DB) {
        for my $id (reverse @nodes) {
            next unless $id;
            $DB->sqlDelete('links', "from_node=$id OR to_node=$id");
            $DB->sqlDelete('nodenote', "nodenote_nodeid=$id");
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

subtest 'moved writeups are put in order' => sub {
    my ($from, $to, $locked) = map { $make->($_, 'e2node', $root) } 'from', 'to', 'locked';
    my $wu = sub {
        my ($i, $e2node, $type, $when) = @_;
        my $id = $make->("wu $i-$when", 'writeup', $writer[$i], { parent_e2node => $e2node, doctext => 'x', wrtype_writeuptype => $type->{node_id} });
        $DB->sqlUpdate('writeup', { publishtime => $when }, "writeup_id=$id");
        $DB->getCache->removeNode($DB->getNodeById($id));
        $DB->insertIntoNodegroup($DB->getNodeById($e2node, 'force'), -1, $id);
        return $id;
    };
    my $order = sub { my ($e2node) = @_; return $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id=? ORDER BY orderby', {}, $e2node) };

    my $y2010 = $wu->(0, $to,   $thing, '2010-01-01 00:00:00');
    my $y2020 = $wu->(1, $to,   $thing, '2020-01-01 00:00:00');
    my $y2015 = $wu->(2, $from, $thing, '2015-01-01 00:00:00');
    my $top   = $wu->(3, $from, $lede,  '2021-01-01 00:00:00');

    my $r = $route->post($editor, '/api/writeup_reparent/reparent', { new_e2node_id => $to, writeup_ids => [$y2015, $top] });
    is($r->{moved_count} // $r->{data}{moved_count}, 2, 'an editor moves two writeups') or diag explain $r;
    is_deeply($order->($to), [$top, $y2010, $y2015, $y2020], 'the lede is first and the rest go by date');
    is_deeply($order->($from), [], '... and the old e2node is empty');

    my $first = $wu->(0, $locked, $thing, '2019-01-01 00:00:00');
    $DB->sqlUpdate('e2node', { orderlock_user => $root->{node_id} }, "e2node_id=$locked");
    $DB->getCache->removeNode($DB->getNodeById($locked));
    $route->post($editor, '/api/writeup_reparent/reparent', { new_e2node_id => $locked, writeup_ids => [$y2015] });
    is_deeply($order->($locked), [$first, $y2015], 'where an editor locked the order, it goes at the end');
};

subtest 'softlinks' => sub {
    my $hub = $make->('hub', 'e2node', $root);
    my $dbh = $DB->{dbh};
    my $ids = $dbh->selectcol_arrayref('SELECT node_id FROM node WHERE type_nodetype=? AND node_id != ? ORDER BY node_id LIMIT 70', {},
        $DB->getType('e2node')->{node_id}, $hub);
    plan skip_all => 'fewer than 70 e2nodes' if @$ids < 70;
    my $hits = 1000;
    $DB->sqlInsert('links', { from_node => $hub, to_node => $_, linktype => 0, hits => $hits-- }) for @$ids;

    my $count = sub { my ($who) = @_; return scalar @{ $route->page($who, $hub)->{e2node}{softlinks} || [] } };
    is($count->(undef), 24, 'a guest gets 24');
    is($count->($writer[0]), 48, 'a member gets 48');
    is($count->($editor), 64, 'an editor gets 64');

    push @{ $Everything::CONF->maintenance_nodes }, $hub;
    is($count->($editor), 0, 'a maintenance node shows none');
    is($count->($writer[0]), 0, '... to anyone');
    pop @{ $Everything::CONF->maintenance_nodes };
};

subtest 'node_forward' => sub {
    my $target = $make->('target', 'e2node', $root);
    my $r = $route->post($root, '/api/node/create', { type => 'node_forward', title => "$stamp forward" });
    is($route->status, 200, 'creating one: HTTP 200');
    ok($r->{success} && $r->{node_id}, '... which works') or diag explain $r;
    my $id = $r->{node_id} || $DB->getNode("$stamp forward", 'node_forward')->{node_id};
    push @nodes, $id;

    my $aim = sub {
        my ($to) = @_;
        my $res = $route->post($root, "/api/admin/node/$id/basicedit", { fields => { doctext => $to } });
        ok($res->{success}, "aimed at \"$to\"") or diag explain $res;
        return $DB->getNodeById($id, 'force')->{doctext};
    };
    is($aim->("$stamp target"), $target, "a title is stored as the e2node's id");
    is($aim->($target), $target, 'an id is stored as it is');
    is($aim->("$stamp nowhere"), "$stamp nowhere", "a title that isn't there is left as typed");
};

done_testing();
