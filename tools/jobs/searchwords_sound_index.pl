#!/usr/bin/perl
#
# searchwords_sound_index.pl -- ONE-OFF (#5118). Adds the index that "Near Matches" searches by,
# soundindex (soundex_value, node_id, word), to the searchwords table of a database that was made
# before it was in nodepack/dbtable/searchwords.xml.
#
# Runs via the maintenance-job facility (cron/run_s3_job.pl; see docs/maintenance-jobs.md):
#   tools/aws/run-fargate-job.sh tools/jobs/searchwords_sound_index.pl              # says what it would do
#   tools/aws/run-fargate-job.sh tools/jobs/searchwords_sound_index.pl E2_APPLY=1   # adds the index
# and on a dev database inside the container, with E2_APPLY=1 in the environment.
#
# The table can be read and written while the index is made (MySQL refuses the change if it can't
# do it that way). It waits at most five seconds for other queries on the table to finish, so that
# searches never queue up behind it; then it gives up and can be run again. Does nothing when the
# index is there. To undo: ALTER TABLE searchwords DROP KEY soundindex.
#
package E2::SoundIndex;

use strict;
use warnings;

my $NAME = 'soundindex';

# The index's columns in order, or an empty list
sub columns {
    my ($dbh, $table) = @_;
    return @{ $dbh->selectcol_arrayref(
        'SELECT column_name FROM information_schema.statistics WHERE table_schema = DATABASE()'
        . ' AND table_name = ? AND index_name = ? ORDER BY seq_in_index', undef, $table, $NAME) };
}

sub run {
    my ($dbh, %options) = @_;
    my $table = $options{table} // 'searchwords';
    my $say   = $options{say}   // sub { print "[sound_index] @_\n" };
    local $dbh->{RaiseError} = 1;
    local $dbh->{PrintError} = 0;

    if (my @columns = columns($dbh, $table)) {
        $say->("$table has $NAME (" . join(', ', @columns) . ') already: nothing to do');
        return 0;
    }
    my $sql = 'ALTER TABLE ' . $dbh->quote_identifier($table) . " ADD KEY $NAME (soundex_value, node_id, word), ALGORITHM=INPLACE, LOCK=NONE";
    my ($rows) = $dbh->selectrow_array('SELECT COUNT(*) FROM ' . $dbh->quote_identifier($table));
    $say->("$table: $rows rows");
    if (!$options{apply}) {
        $say->("dry run, nothing changed. With E2_APPLY=1: $sql");
        return 0;
    }

    $dbh->do('SET SESSION lock_wait_timeout = 5');
    my $start = time;
    $dbh->do($sql);
    $say->("added $NAME (" . join(', ', columns($dbh, $table)) . ') in ' . (time - $start) . ' s');
    return 1;
}

package main;

if (!caller) {
    require lib;
    lib->import(qw(/var/everything/ecore /var/libraries/lib/perl5));
    require Everything;
    Everything::initEverything('everything');
    no warnings 'once'; # it's set in Everything, which is only loaded here
    E2::SoundIndex::run($Everything::DB->getDatabaseHandle(), apply => $ENV{E2_APPLY});
}

1;
