#!/usr/bin/perl -w

# "Near Matches" looks words up by how they sound (#5118): the index for it is in the table's
# definition, and tools/jobs/searchwords_sound_index.pl adds it to a database made before that.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;

initEverything('development-docker');
my $dbh  = $Everything::DB->getDatabaseHandle();
my $ROOT = "$FindBin::Bin/..";
my $T    = "sound_index_test_$$";

open my $fh, '<', "$ROOT/nodepack/dbtable/searchwords.xml" or die $!;
my ($create) = do { local $/; <$fh> } =~ m{<_create_table_statement>(.+?)</_create_table_statement>}s;
close $fh;
$create =~ s/`searchwords`/`$T`/;
$dbh->do($create);
END { $dbh->do("DROP TABLE IF EXISTS $T") if $dbh }

$dbh->do("INSERT INTO $T (word, node_id, soundex_value) VALUES " . join(',', map { "('word$_', $_, 'S" . ($_ % 200) . "')" } 1 .. 2000));
$dbh->do("ANALYZE TABLE $T");
my $lookup = sub {
    return $dbh->selectrow_hashref("EXPLAIN SELECT node_id, SUM((word = 'word7') + (soundex_value = 'S7')) FROM $T WHERE soundex_value IN ('S7') GROUP BY node_id");
};

require_ok("$ROOT/tools/jobs/searchwords_sound_index.pl");
my @said;
my $run = sub { @said = (); return E2::SoundIndex::run($dbh, table => $T, say => sub { push @said, "@_" }, @_) };

subtest 'a new database has the index' => sub {
    is_deeply([E2::SoundIndex::columns($dbh, $T)], [qw(soundex_value node_id word)], 'its columns');
    is($lookup->()->{key}, 'soundindex', 'a lookup by sound uses it');
    is($run->(apply => 1), 0, 'the job has nothing to do');
    like($said[-1], qr/nothing to do/, 'and says so');
};

subtest 'an older database gets it' => sub {
    $dbh->do("ALTER TABLE $T DROP KEY soundindex");
    is($run->(), 0, 'a dry run');
    like($said[-1], qr/dry run, nothing changed/, 'says so');
    is_deeply([E2::SoundIndex::columns($dbh, $T)], [], 'and changes nothing');

    is($run->(apply => 1), 1, 'applied');
    is_deeply([E2::SoundIndex::columns($dbh, $T)], [qw(soundex_value node_id word)], 'the same index as in a new one');
    is($lookup->()->{key}, 'soundindex', 'a lookup by sound uses it');
    is($run->(apply => 1), 0, 'running it again changes nothing');
};

done_testing();
