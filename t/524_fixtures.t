#!/usr/bin/perl
#
# db/schema and db/fixtures: the tables and nodes every dev database starts with (#5219). A database of its own is
# made from them here, as tools/qareload.pl makes a new one, and dropped at the end.
#
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use File::Basename;
use JSON;
use Test::More;
use Everything;

initEverything('development-docker');
my $ROOT = "$FindBin::Bin/..";
my $dbh  = $Everything::DB->getDatabaseHandle();
my $made = "e2_fixtures_test_$$";
my ($main) = $dbh->selectrow_array('SELECT DATABASE()');
END { local $?; $dbh->do("DROP DATABASE IF EXISTS $made") if $dbh && $made }

my $read = sub { my ($file) = @_; open my $in, '<:raw', $file or die "$file: $!"; local $/ = undef; return scalar <$in> };
my %nodes = map { basename($_, '.json') => decode_json($read->($_)) } glob "$ROOT/db/fixtures/nodes/*.json";

subtest 'the files' => sub {
    my %type = map { $_->{title} => $_->{node_id} } @{ $nodes{nodetype} };
    is_deeply([ grep { !$type{$_} } sort keys %nodes ], [], 'each is named after a nodetype');
    my %seen;
    $seen{ $_->{node_id} }++ foreach map { @$_ } values %nodes;
    is_deeply([ grep { $seen{$_} > 1 } sort keys %seen ], [], 'no id is used twice');
    foreach my $type (sort keys %nodes) {
        my @ids = map { $_->{node_id} } @{ $nodes{$type} };
        is("@ids", join(' ', sort { $a <=> $b } @ids), "$type is in the order of the ids");
    }
};

subtest 'a new database' => sub {
    my ($plan) = $read->("$ROOT/db/schema/sqitch.plan");
    my @changes = map { /^([\w-]+) .*\d{4}-\d\d-\d\dT/ ? $1 : () } split /\n/, $plan;
    is($changes[0], 'baseline', 'starts with the baseline');
    $dbh->do("CREATE DATABASE $made DEFAULT CHARACTER SET=utf8mb4 COLLATE utf8mb4_0900_ai_ci");
    $dbh->do("USE $made");
    foreach my $change (@changes) {
        ok(-e "$ROOT/db/schema/$_/$change.sql", "$change has its $_ script") foreach qw(deploy revert verify);
        $dbh->do($_) foreach grep { /\S/ } split /;\n/, $read->("$ROOT/db/schema/deploy/$change.sql") =~ s/^--.*\n//gmr;
    }
    $dbh->do("USE $main");

    my $conf  = $Everything::CONF;
    my @login = map { quotemeta } "--host=" . $conf->everything_dbserv, '--user=' . $conf->everyuser, '--password=' . $conf->everypass, "--database=$made";
    my $run   = sub { my $out = `$^X $ROOT/tools/fixtures.pl @login @_ 2>&1`; is($?, 0, "fixtures.pl $_[0]") or diag($out); return $out };
    like($run->('load'), qr/^Loaded \d+ rows/, 'takes the fixtures');
    is($dbh->selectrow_array("SELECT COUNT(*) FROM $made.node"), scalar(map { @$_ } values %nodes), 'and has them all');
    is_deeply($dbh->selectcol_arrayref("SELECT node_id FROM $made.node WHERE type_nodetype NOT IN (SELECT nodetype_id FROM $made.nodetype)"), [], 'each of a type it has');

    foreach my $type (qw(nodetype user setting superdoc room)) {
        my $shown = decode_json($run->(show => map { $_->{node_id} } @{ $nodes{$type} }));
        delete $_->{createtime}, delete @{ $_->{document} || {} }{'edittime'}, delete @{ $_->{roomdata} || {} }{'lastused_date'} foreach @$shown;
        is_deeply($shown, $nodes{$type}, "show gives each $type as its file has it");
    }
};

subtest 'this database has the tables too' => sub {
    my $names = sub { return $dbh->selectcol_arrayref('SELECT table_name FROM information_schema.tables WHERE table_schema=? ORDER BY 1', undef, @_) };
    my %here = map { $_ => 1 } @{ $names->($main) };
    is_deeply([ grep { !$here{$_} } @{ $names->($made) } ], [], 'each one');
};

done_testing();
