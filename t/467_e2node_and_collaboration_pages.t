#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# What an e2node's page and a collaboration's page list, as a guest, a member, the author and an
# editor open them.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestRoute;

initEverything 'everything';

my $DB    = $Everything::DB;
my $APP   = $Everything::APP;
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $stamp = "Listed $$ " . time;

my %who = (guest => undef, map { $_->[0] => $DB->getNode($_->[1], 'user') } [ member => 'normaluser21' ], [ author => 'normaluser22' ], [ editor => 'e2e_editor' ]);
plan skip_all => 'needs the seeded members' if grep { !$who{$_} } qw(member author editor);
my $author = $who{author}{node_id};
my @made;

sub make {
    my ($title, $type, $data) = @_;
    my $id = $DB->insertNode("$stamp $title", $type, $DB->getNode('root', 'user'), $data || {}, 1) or die "could not make $title";
    unshift @made, $id;
    $DB->sqlUpdate('node', { author_user => $author }, 'node_id=' . int($id));
    $DB->getNodeById($id, 'force');
    return $id;
}

sub clean_up {
    while (my $id = shift @made) {
        $DB->sqlDelete('nodegroup', 'nodegroup_id=' . int($id));
        $DB->nukeNode($DB->getNodeById($id, 'force'), -1, 1, 1);
        $DB->sqlDelete('tomb', 'node_id=' . int($id));
    }
    return;
}
END { clean_up() if @made }

sub put_in {
    my ($group, @ids) = @_;
    $DB->insertIntoNodegroup($DB->getNodeById($group, 'force'), -1, $_) for @ids;
    $DB->getNodeById($group, 'force');
    return;
}

subtest 'an e2node lists its published writeups' => sub {
    my ($filled, $only, $empty) = map { make($_, 'e2node') } qw(filled only empty);
    my $writeup = make('filled (thing)', 'writeup', { parent_e2node => $filled, doctext => 'All about it',
        wrtype_writeuptype => $DB->getNode('thing', 'writeuptype')->{node_id}, publishtime => scalar $DB->sqlSelect('NOW()') });
    my $draft = make('draft', 'draft', { doctext => 'Back to the drawing board', publication_status => $DB->getNode('private', 'publication_status')->{node_id} });
    put_in($filled, $writeup, $draft);
    put_in($only, $draft);

    for my $name (qw(guest member author editor)) {
        my $listed = sub { return [ map { $_->{node_id} } @{ $route->page($who{$name}, $_[0])->{e2node}{group} || [] } ] };
        is_deeply($listed->($filled), [$writeup], "$name: the writeup");
        is_deeply($listed->($only), [], "$name: none where there is none yet");
    }
    my $node = $APP->node_by_id($only);
    is($node->metadescription, $APP->node_by_id($empty)->metadescription, 'one with none is described like any other');
    is($node->publishtime, undef, 'and has no date');
};

subtest 'a public collaboration shows its text, and its members to each other' => sub {
    my $collab = make('collaboration', 'collaboration', { doctext => 'Our text', public => 1 });
    put_in($collab, $author);
    for my $case ([ guest => 0 ], [ member => 0 ], [ author => 1 ], [ editor => 1 ]) {
        my ($name, $in) = @$case;
        my $page = $route->page($who{$name}, $collab);
        is($page->{collaboration}{doctext}, 'Our text', "$name: the text");
        is_deeply([ map { $_->{node_id} } @{ $page->{members} || [] } ], [ $in ? $author : () ], '  and ' . ($in ? 'who is in it' : 'no members'));
    }
};

clean_up();
is($DB->sqlSelect('COUNT(*)', 'node', 'title LIKE ' . $DB->quote("$stamp%")), 0, 'nothing left behind');

done_testing();
