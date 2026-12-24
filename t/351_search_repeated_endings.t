#!/usr/bin/perl -w
#
# A search finds titles with words that end in a repeated letter or digit, such as "2000". Words
# are trimmed (plurals, a doubled last letter) once when a title is indexed, and once when it's
# searched for (#4991).
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;

initEverything 'everything';
my $DB   = $Everything::DB;
my $APP  = $Everything::APP;
my $root = $DB->getNode('root', 'user');

my @made;
END { for my $id (@made) { my $node = $DB->getNodeById($id, 'force') or next; $DB->nukeNode($node, -1, 1) } }

my $found = sub {
    my ($words, $soundex) = @_;
    return { map { $_->{node_id} => 1 } @{ $APP->searchNodeName($words, ['e2node'], $soundex, 1) } };
};

my $run = join q{}, map { ('b', 'c', 'd', 'f', 'g')[rand 5] . ('a', 'o', 'u')[rand 3] } 1 .. 5;
for my $word ("${run}2000", "${run}rrr", "${run}kes", "${run}ned") {
    my $id = $DB->insertNode("A title with $word in it", 'e2node', $root, {});
    push @made, $id;
    ok($found->($word)->{$id}, "a search finds the title with $word");
    ok($found->("something else $word")->{$id}, '...along with other words');
}

done_testing();
