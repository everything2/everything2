#!/usr/bin/perl -w
#
# The lists of random e2nodes and of recently cooled writeups: what's on them, and that making them doesn't read
# everything there is (#5086).
#
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Node::e2node;
use Everything::DataStash::coolnodes;
use TestSeed;

initEverything 'everything';
my $DB   = $Everything::DB;
my $APP  = $Everything::APP;
my $root = $DB->getNode('root', 'user');

my @made;
END {
    if ($DB) {
        $DB->sqlDelete('coolwriteups', 'coolwriteups_id IN (' . join(',', @made) . ')') if @made;
        for my $id (reverse @made) { my $node = $DB->getNodeById($id, 'force') or next; $DB->nukeNode($node, -1, 1) }
        TestSeed::cleanup($DB);
    }
}

sub add {
    my ($title, $type, $author, $data) = @_;
    my $id = $DB->insertNode($title, $type, $author || $root, $data || {}, 1) or die "not made: $title";
    push @made, $id;
    return $id;
}

subtest 'random e2nodes' => sub {
    my $filled = add("Filled $$", 'e2node');
    add("Empty $$", 'e2node');
    $DB->sqlInsert('nodegroup', { nodegroup_id => $filled, nodegroup_rank => 0, node_id => 2_000_000_003, orderby => 0 });

    my $random = Everything::Node::e2node->random(12);
    is(scalar @$random, 12, 'as many as asked for');
    my %seen = map { $_->{node_id} => $_->{title} } @$random;
    is(scalar keys %seen, 12, '...each of them once');
    my $ids = join ',', keys %seen;
    is($DB->sqlSelect('COUNT(DISTINCT e2node_id)', 'e2node JOIN nodegroup ON nodegroup_id = e2node_id', "e2node_id IN ($ids)"), 12, '...all e2nodes that are not empty');
    my ($id) = keys %seen;
    is($seen{$id}, $DB->sqlSelect('title', 'node', "node_id=$id"), '...with their titles');
    is(scalar @{ Everything::Node::e2node->random }, 1, 'one, if nobody says');
    isnt(join(',', map { $_->{node_id} } @$random), join(',', map { $_->{node_id} } @{ Everything::Node::e2node->random(12) }), 'others the next time');
};

subtest 'recently cooled writeups' => sub {
    my $author = TestSeed::make_user($DB, $APP, label => 'cooled');
    my $e2node = add("Cooled $$", 'e2node');
    my @writeups = map { add("Cooled $$ (idea $_)", 'writeup', $author, { parent_e2node => $e2node, cooled => $_ }) } 1, 2;
    # The first has the oldest C! and the newest one
    $DB->{dbh}->do('INSERT INTO coolwriteups (coolwriteups_id, cooledby_user, tstamp) VALUES (?, 1, NOW() + INTERVAL 50 SECOND), (?, 2, NOW() + INTERVAL 40 SECOND), (?, 3, NOW() + INTERVAL 30 SECOND)',
        undef, @writeups[ 0, 1, 0 ]);

    my $list;
    {
        no warnings 'redefine';
        local *Everything::DataStash::generate = sub { return $_[1] };
        $list = Everything::DataStash::coolnodes->new->generate;
    }
    my @ours = grep { my $id = $_->{coolwriteups_id}; grep { $_ == $id } @writeups } @$list;
    is_deeply([ map { $_->{coolwriteups_id} } @ours ], \@writeups, 'the one with the latest C! is first, and each is there once');
    is_deeply({ %{ $ours[0] }{qw(wu_author parentNode parentTitle writeupCooled)} },
        { wu_author => $author->{title}, parentNode => $e2node, parentTitle => "Cooled $$", writeupCooled => 1 }, 'with what the lists show');
    cmp_ok(scalar @$list, '<=', 30, 'at most thirty');
    is_deeply([ map { $_->{latest_cool} } @$list ], [ reverse sort map { $_->{latest_cool} } @$list ], 'the latest first');
};

done_testing();
