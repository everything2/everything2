#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 295_searchwords_long_words.t
#
# A title word whose SOUNDEX() is longer than searchwords.soundex_value
# (char(10)) must still index the node, and search must still find it, by the
# word and by its sound (#4797). Dev runs MySQL in strict mode, which refuses
# an over-long value outright; prod's non-strict mode would cut it to 10.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Application;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/;
};

initEverything('development-docker');

my $APP  = $Everything::APP;
my $root = $DB->getNode('root', 'user');
ok($DB && $APP && $root, 'Database, application and root');

like($DB->sqlSelect('@@SESSION.sql_mode'), qr/STRICT_(TRANS|ALL)_TABLES/, 'dev runs in strict mode');

# 18 letters from b/d/l/m/r with no two the same in a row: every letter after
# the first adds a SOUNDEX digit, so SOUNDEX() is 18 characters. Random, so the
# word is this run's own.
my @letters = qw(b d l m r);
my $word = $letters[rand @letters];
while (length $word < 18) {
    my $next = $letters[rand @letters];
    $word .= $next unless $next eq substr($word, -1);
}
my $soundex = $DB->sqlSelect('SOUNDEX(' . $DB->quote($word) . ')');
cmp_ok(length $soundex, '>', 10, "SOUNDEX('$word') is longer than the column ($soundex)");

my $title = "Searchword test $word";
my $node_id = $DB->insertNode($title, 'e2node', $root, { title => $title });
ok($node_id, 'the node is created');

subtest 'the long word is indexed' => sub {
    my $row = $DB->sqlSelectHashref('word, soundex_value', 'searchwords',
        "node_id=$node_id AND word=" . $DB->quote($word));
    ok($row, 'a searchwords row for the word');
    is($row->{soundex_value}, substr($soundex, 0, 10), 'its sound, cut to 10 characters') if $row;
};

subtest 'search finds it' => sub {
    my $by_word = Everything::Search->titles($word);
    ok((grep { $_->{node_id} == $node_id } @{ $by_word || [] }), 'by the word');

    my $by_sound = Everything::Search->titles($word, sounds_like => 1);
    ok((grep { $_->{node_id} == $node_id } @{ $by_sound || [] }), 'by its sound');
};

END {
    # By title too: if the insert dies partway, the node exists but $node_id was never set.
    if ($DB && $title) {
        $node_id ||= $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title));
        if ($node_id) {
            my $n = $DB->getNodeById($node_id, 'force');
            $DB->nukeNode($n, -1, 0, 1) if $n;
            $DB->sqlDelete('searchwords', "node_id=$node_id");
        }
    }
}

done_testing();
