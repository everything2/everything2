#!/usr/bin/perl
#
# db/schema after the baseline: each change is complete, and says how it treats a table that's in use. And the job
# that applies them to production (tools/jobs/run_schema_change.pl, #5222), with a stand-in for sqitch.
#
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use File::Temp qw(tempdir);
use Test::More;
use Everything;

initEverything('development-docker');
my $ROOT   = "$FindBin::Bin/..";
my $SCHEMA = "$ROOT/db/schema";
my $read   = sub { my ($file) = @_; open my $in, '<', $file or die "$file: $!"; local $/ = undef; return scalar <$in> };
my @plan   = map { /\A([a-z]\w*)\s/ ? $1 : () } split /\n/, $read->("$SCHEMA/sqitch.plan");

subtest 'the changes' => sub {
    is($plan[0], 'baseline', 'start with the tables production had');
    foreach my $kind (qw(deploy revert verify)) {
        my @files = map { m{([^/]+)\.sql\z} } glob "$SCHEMA/$kind/*.sql";
        is("@{[ sort @files ]}", "@{[ sort @plan ]}", "each has its $kind script");
    }
    foreach my $change (@plan[ 1 .. $#plan ]) {
        my $sql = $read->("$SCHEMA/deploy/$change.sql") =~ s/^--.*//gmr;
        my @alters = grep { /\A\s*ALTER\s+TABLE\b/i } split /;/, $sql;
        cmp_ok(scalar @alters, '<=', 1, "$change alters one table at most: MySQL can't undo half of it");
        # Otherwise MySQL picks one that may stop everybody from writing to the table until it's done
        ok(!(grep { !/\bALGORITHM\s*=/i } @alters), '  and says which ALGORITHM') if @alters;
    }
};

my $dbh = $Everything::DB->getDatabaseHandle();
my $log = "e2_schema_test_$$";
$dbh->do("CREATE DATABASE $log");
END { local $?; $dbh->do("DROP DATABASE IF EXISTS $log") if $dbh && $log }

my $dir = tempdir(CLEANUP => 1);
mkdir "$dir/$_" for qw(bin tmp);
open my $stub, '>', "$dir/bin/sqitch" or die $!;
print {$stub} qq{#!/bin/sh\necho "\$*" >> $dir/ran\n[ ! -e $dir/fails ]\n};
close $stub;
chmod 0755, "$dir/bin/sqitch";

system("cd $SCHEMA && { cat $ROOT/tools/jobs/run_schema_change.pl; printf '\\n__DATA__\\n'; tar -czf - . | base64; } > $dir/job.pl") == 0 or die 'no job';
my $run = sub {
    my ($do) = @_;
    unlink "$dir/ran";
    local %ENV = (%ENV, E2_SCHEMA_DO => $do, E2_SCHEMA_REGISTRY => $log, TMPDIR => "$dir/tmp", PATH => "$dir/bin:$ENV{PATH}");
    delete $ENV{PERL5LIB};
    my $said = `$^X $dir/job.pl 2>&1`;
    return { exit => $? >> 8, said => $said, ran => -e "$dir/ran" ? [ map { /\A(.*?) --target \S+ --registry \S+ ?(.*)/ ? "$1 $2" : $_ } split /\n/, $read->("$dir/ran") ] : [] };
};

subtest 'before the baseline is recorded' => sub {
    for my $do (qw(status deploy)) {
        my $r = $run->($do);
        isnt($r->{exit}, 0, "$do stops");
        like($r->{said}, qr/baseline isn't recorded yet/, '  and says why');
        is_deeply($r->{ran}, [], '  having run nothing');
    }
    is_deeply($run->('baseline')->{ran}, [ 'deploy --log-only --to baseline', 'verify --to baseline' ], 'recording it only writes it down, and checks the tables are there');
    isnt($run->('everything')->{exit}, 0, 'nothing else is understood');
};

subtest 'when making sqitch\'s records stopped halfway' => sub {
    my $half = sub { $dbh->do("CREATE DATABASE IF NOT EXISTS $log"); $dbh->do("CREATE TABLE $log.$_ (`change` VARCHAR(255), project VARCHAR(255))") for qw(changes releases) };
    my $left = sub { return scalar $dbh->selectrow_array('SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = ?', undef, $log) };
    $half->();
    $run->('status');
    is($left->(), 2, 'asking for the status leaves them');
    my $r = $run->('baseline');
    is_deeply([ $r->{exit}, $left->() ], [ 0, 0 ], 'recording the baseline starts them again');
    $half->();
    $dbh->do("INSERT INTO $log.changes VALUES ('something', 'everything')");
    $r = $run->('baseline');
    isnt($r->{exit}, 0, 'but not if there is anything in them');
    is($left->(), 2, '  which is kept');
    $dbh->do("DROP TABLE $log.$_") for qw(changes releases);
};

subtest 'after it' => sub {
    $dbh->do("CREATE TABLE $log.changes (`change` VARCHAR(255), project VARCHAR(255))");
    $dbh->do("CREATE TABLE $log.releases (version FLOAT)");
    $dbh->do("INSERT INTO $log.releases VALUES (1.1)");
    my $record = sub { $dbh->do("INSERT INTO $log.changes VALUES (?, 'everything')", undef, $_) for @_ };
    $record->('baseline');

    isnt($run->('baseline')->{exit}, 0, "it can't be recorded twice");
    my $r = $run->('status');
    is($r->{exit}, 0, 'the status can be asked for');
    is_deeply([ glob "$dir/tmp/*" ], [], '  and it clears up after itself');
    is_deeply($r->{ran}, [], '  which runs nothing');
    like($r->{said}, qr/waiting: \Q@{[ join ', ', @plan[ 1 .. $#plan ] ]}\E\n/, '  lists what is left');
    like($r->{said}, qr/^DROP TABLE IF EXISTS mysqlproc/m, '  and shows its SQL');

    $r = $run->('deploy');
    is_deeply($r->{ran}, ['deploy --verify --mode change'], 'which is then applied, a change at a time');
    is($r->{exit}, 0, '  and done');
    open my $fails, '>', "$dir/fails" or die $!;
    isnt($run->('deploy')->{exit}, 0, 'one that fails is a job that fails');

    $record->(@plan[ 1 .. $#plan ]);
    $r = $run->('deploy');
    is_deeply([ $r->{exit}, $r->{ran} ], [ 0, [] ], 'with nothing left there is nothing to do');
};

subtest 'what a deploy lists (run-schema-change.sh waiting)' => sub {
    # A stand-in for the read-only query function: the answer goes to the file named after the output format
    open my $aws, '>', "$dir/bin/aws" or die $!;
    print {$aws} qq{#!/bin/bash\nfor a; do [[ "\$a" == /* ]] && cp $dir/answer "\$a"; done; true\n};
    close $aws;
    chmod 0755, "$dir/bin/aws";
    my $waiting = sub {
        open my $answer, '>', "$dir/answer" or die $!;
        print {$answer} $_[0];
        close $answer;
        local $ENV{PATH} = "$dir/bin:$ENV{PATH}";
        my $said = `bash $ROOT/tools/aws/run-schema-change.sh waiting 2>/dev/null`;
        return [ $? >> 8 ? 'failed' : 'ok', split /\n/, $said ];
    };
    my $rows = sub { return '{"rows":[' . join(',', map { qq({"change":"$_"}) } @_) . '],"truncated":false}' };
    is_deeply($waiting->('{"error":"MySQL error: (1049, \\"Unknown database \'sqitch\'\\")"}'), [ 'ok', @plan ], 'everything, before the baseline is recorded');
    is_deeply($waiting->($rows->('baseline')), [ 'ok', @plan[ 1 .. $#plan ] ], 'then what came after it');
    is_deeply($waiting->($rows->(@plan)), ['ok'], 'and nothing once production has it all');
    is($waiting->('{"error":"Access denied"}')->[0], 'failed', "but not being able to tell isn't nothing");
};

done_testing;
