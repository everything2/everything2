#!/usr/bin/perl -w

# The SQL change job (tools/jobs/run_sql_change.pl) and its launcher (#3036): a change is made
# only when every row count is as expected, and a dry run never changes anything.

use strict;
use warnings;
use utf8;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use File::Temp qw(tempdir);
use JSON;
use Everything;

initEverything('development-docker');
my $dbh  = $Everything::DB->getDatabaseHandle();
my $ROOT = "$FindBin::Bin/..";
my $JOB  = "$ROOT/tools/jobs/run_sql_change.pl";
my $dir  = tempdir(CLEANUP => 1);
my $T    = "sql_change_test_$$";

# prove -I hands its library path to the programs a test starts. The job gets none in production.
delete $ENV{PERL5LIB};

$dbh->do("CREATE TABLE $T (id INT NOT NULL PRIMARY KEY, grp INT NOT NULL, txt VARCHAR(10) NOT NULL) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
$dbh->do("CREATE TABLE ${T}_old (id INT NOT NULL PRIMARY KEY) ENGINE=MyISAM");
END { $dbh->do("DROP TABLE IF EXISTS $T, ${T}_old") if $dbh }

sub reset_rows {
    $dbh->do("DELETE FROM $T");
    $dbh->do("INSERT INTO $T (id, grp, txt) VALUES " . join(',', map { "($_," . ($_ <= 7 ? 1 : 2) . ",'row')" } 1 .. 10));
    return;
}
sub count_rows { my ($where) = @_; return $dbh->selectrow_array("SELECT COUNT(*) FROM $T WHERE $where") }

sub write_file {
    my ($name, $text) = @_;
    open my $fh, '>:encoding(UTF-8)', "$dir/$name" or die $!;
    print $fh $text;
    close $fh;
    return "$dir/$name";
}

sub run_job {
    my ($sql, %env) = @_;
    local %ENV = (%ENV, E2_SQL_FILE => write_file('change.sql', $sql), %env);
    my $out = qx($^X $JOB 2>&1);
    return ($? >> 8, $out);
}

subtest 'files that are refused' => sub {
    require $JOB;
    my @bad = (
        ["DELETE FROM a WHERE id=1;",                                   qr/say how many rows/,      'no expected count'],
        ["-- expect: some\nDELETE FROM a WHERE id=1;",                  qr/whole number/,           'a count that is not a number'],
        ["-- expect: 1\nDELETE FROM a;",                                qr/must have a WHERE/,      'DELETE without a WHERE'],
        ["-- expect: 1\nUPDATE a SET b=1;",                             qr/must have a WHERE/,      'UPDATE without a WHERE'],
        ["-- expect: 1\nUPDATE a SET b='WHERE 1';",                     qr/must have a WHERE/,      'a WHERE inside a string'],
        ["-- expect: 1\nUPDATE a SET b=(SELECT c FROM d WHERE e=1);",   qr/must have a WHERE/,      'a WHERE inside a subquery'],
        ["-- expect: 1\nUPDATE a -- WHERE\nSET b=1;",                   qr/must have a WHERE/,      'a WHERE inside a comment'],
        ["-- expect: 1\nDELETE FROM a WHERE id=1 LIMIT 1;",             qr/ORDER BY or LIMIT/,      'a LIMIT'],
        ["-- expect: 1\nDELETE a FROM a JOIN b ON a.id=b.id WHERE 1;",  qr/exactly one table/,      'DELETE from a join'],
        ["-- expect: 1\nDELETE FROM a USING a JOIN b WHERE 1;",         qr/DELETE FROM/,            'DELETE ... USING'],
        ["-- expect: 1\nUPDATE a, b SET a.c=1 WHERE a.id=b.id;",        qr/exactly one table/,      'UPDATE of two tables'],
        ["-- expect: 1\nDROP TABLE a;",                                 qr/DROP isn't allowed/,     'DROP'],
        ["-- expect: 1\nALTER TABLE a ADD b INT;",                      qr/ALTER isn't allowed/,    'ALTER'],
        ["-- expect: 1\nCOMMIT;",                                       qr/COMMIT isn't allowed/,   'COMMIT'],
        ["-- expect: 1\nREPLACE INTO a VALUES (1);",                    qr/REPLACE isn't allowed/,  'REPLACE'],
        ["-- expect: 1\n/*!50000 DROP TABLE a */;",                     qr/only "-- " comments/,    'a comment MySQL would run'],
        ["-- expect: 1\nSELECT 1; DELETE FROM a WHERE id=1;",           qr/say how many rows/,      'a second statement without a count'],
        ["-- expect: 1\nDELETE FROM a WHERE id=1",                      qr/semicolon/,              'no semicolon at the end'],
        ["-- expect: 1\nDELETE FROM a WHERE t='x;",                     qr/quote isn't closed/,     'an unclosed quote'],
        ["-- expect: 1\n",                                              qr/no statement after/,     'a count with no statement'],
        ["DELETE FROM a\n-- expect: 1\nWHERE id=1;",                    qr/before the statement/,   'a count inside the statement'],
        ["-- expect: 1\nUPDATE user SET lasttime=NOW() WHERE user_id=1;",       qr/lasttime/,       'writing lasttime'],
        ["-- expect: 1\nUPDATE `user` SET GP=1, `lasttime`=NULL WHERE user_id=1;", qr/lasttime/,    'writing lasttime, quoted'],
        ["-- expect: 1\nINSERT INTO user (user_id) VALUES (1);",        qr/accounts/,               'inserting an account'],
        ["-- expect: 1\nINSERT INTO a (b) VALUES (1) ON DUPLICATE KEY UPDATE b=2;", qr/ON DUPLICATE/, 'an insert that may update'],
        ["-- expect: 1\nUPDATE user SET GP=1 WHERE user_id=1;",         qr/list the columns/,       'the user table without columns to copy'],
        ["-- expect: 1\n-- backup: user_id, passwd\nUPDATE user SET GP=1 WHERE user_id=1;", qr/must not be copied/, 'copying a password'],
        ["-- expect: 1\n-- batch: 5\nDELETE FROM a WHERE id=1;\n-- expect: 1\nSELECT 1;", qr/only one/, 'a batch beside another statement'],
        ["-- just a comment\n",                                         qr/no statements/,          'an empty file'],
    );
    for (@bad) {
        my ($sql, $error, $label) = @$_;
        my @got = eval { E2::SQLChange::parse($sql) };
        like($@, $error, $label);
    }
};

subtest 'reading a file' => sub {
    my @c = E2::SQLChange::parse(<<'SQL');
-- A heading; with a semicolon and an unmatched ' quote
-- expect: 2
DELETE FROM a WHERE t IN ('one; two', 'it''s', 'back\'slash') -- why; not
  AND id > 1;   -- a note
-- expect: 1
-- backup: user_id, GP
UPDATE user SET GP=1 WHERE user_id=5 AND lasttime < '2001-01-01';
SQL
    is(scalar(@c), 2, 'semicolons in strings and comments do not end a statement');
    is($c[0]{where} =~ s/\s+/ /gr, q{t IN ('one; two', 'it''s', 'back\'slash') AND id > 1}, 'the WHERE is found whole');
    is_deeply(E2::SQLChange::plan(@c)->[1],
        { table => 'user', where => q{user_id=5 AND lasttime < '2001-01-01'}, columns => 'user_id, GP', key => 'user_id', expect => 1 },
        'the copy uses the listed columns; reading lasttime is fine');
};

subtest 'every change file in the repo is valid' => sub {
    my @files = glob "$ROOT/tools/sql-changes/*.sql";
    ok(scalar(@files), 'there are change files');
    for my $file (@files) {
        ok(eval { my @c = E2::SQLChange::parse(E2::SQLChange::read_file($file)); 1 }, $file =~ s{.*/}{}r) or diag($@);
    }
};

subtest 'dry run and apply' => sub {
    reset_rows();
    my $sql = "-- expect: 7\nDELETE FROM $T WHERE grp=1;\n-- expect: 3\nSELECT id FROM $T;\n"
        . "-- expect: 1\nINSERT INTO $T (id, grp, txt) VALUES (99, 3, 'café “x”');\n";
    my ($code, $out) = run_job($sql);
    is($code, 0, 'a dry run with the right counts succeeds');
    like($out, qr/every count is right\. Dry run: nothing was changed/, 'and says so');
    is(count_rows('1'), 10, 'and changes nothing');

    ($code, $out) = run_job($sql, E2_APPLY => 1);
    is($code, 0, 'applying it succeeds');
    is(count_rows('grp=1'), 0, 'the rows are deleted');
    is($dbh->selectrow_array("SELECT txt FROM $T WHERE id=99"), 'café “x”', 'text beyond ASCII is stored as written');

    ($code, $out) = run_job($sql, E2_APPLY => 1);
    is($code, 1, 'applying it again fails');
    like($out, qr/WRONG expected 7, got 0/, 'because the counts no longer match');
    is(count_rows('1'), 4, 'and changes nothing');
};

subtest 'anything unexpected undoes everything' => sub {
    reset_rows();
    my ($code, $out) = run_job("-- expect: 7\nDELETE FROM $T WHERE grp=1;\n-- expect: 9\nDELETE FROM $T WHERE grp=2;\n", E2_APPLY => 1);
    is($code, 1, 'one wrong count fails the change');
    is(count_rows('1'), 10, 'and the right one is undone too');

    ($code, $out) = run_job("-- expect: 7\nDELETE FROM $T WHERE grp=1;\n-- expect: 1\nDELETE FROM $T WHERE nosuch=2;\n", E2_APPLY => 1);
    is($code, 1, 'an error fails the change');
    is(count_rows('1'), 10, 'and earlier statements are undone');

    ($code, $out) = run_job("-- expect: 1\nUPDATE $T SET txt='much longer than ten' WHERE id=1;\n", E2_APPLY => 1);
    is($code, 1, 'text that does not fit is an error');
    is(count_rows("txt='row'"), 10, 'and is not cut short');

    ($code, $out) = run_job("-- expect: 0\nDELETE FROM ${T}_old WHERE id=1;\n", E2_APPLY => 1);
    like($out, qr/can't be rolled back/, 'a table without transactions is refused');
    is($code, 1, 'and fails');
};

subtest 'batches' => sub {
    reset_rows();
    my $sql = "-- expect: 7\n-- batch: 3\nUPDATE $T SET grp=0 WHERE grp=1;\n";
    my ($code, $out) = run_job($sql);
    is($code, 0, 'a dry run succeeds');
    is(count_rows('grp=1'), 7, 'and changes nothing');

    ($code, $out) = run_job($sql, E2_APPLY => 1);
    is($code, 0, 'applying it succeeds');
    is(count_rows('grp=0'), 7, 'every row is changed');
    like($out, qr/committed 3 of 7.*committed 6 of 7.*committed 7 of 7/s, 'three at a time');

    $dbh->do("UPDATE $T SET grp=1 WHERE id <= 2");
    ($code, $out) = run_job($sql, E2_APPLY => 1);
    is($code, 1, 'fewer rows than expected is refused');
    is(count_rows('grp=1'), 2, 'and changes nothing');
    ($code, $out) = run_job($sql, E2_APPLY => 1, E2_RESUME => 1);
    is($code, 0, 'unless it is resuming');
    is(count_rows('grp=1'), 0, 'which finishes the rest');

    reset_rows();
    ($code, $out) = run_job("-- expect: 7\n-- batch: 3\nUPDATE $T SET txt='new' WHERE grp=1;\n", E2_APPLY => 1);
    is($code, 1, 'an UPDATE whose rows still match afterwards is refused');
    is(count_rows("txt='new'"), 0, 'and changes nothing');
};

# The launcher, with a stand-in for the aws command: queries go to the dev database and the
# "task" runs the uploaded file here.
ok(-x "$ROOT/tools/aws/$_", "$_ can be run as a command") for qw(run-sql-change.sh run-fargate-job.sh);

subtest 'the launcher' => sub {
    plan skip_all => 'needs jq' unless qx(which jq);
    my $bin = tempdir(CLEANUP => 1);
    my $stub = <<'STUB';
#!/usr/bin/perl
use strict; use warnings; no warnings 'once';    # the launcher reads stderr too
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use JSON;
my $args = join ' ', @ARGV;
my $dir = $ENV{STUB_DIR};
sub slurp { open my $fh, '<', $_[0] or die "$_[0]: $!"; local $/; return scalar <$fh> }
sub spew  { open my $fh, '>', $_[0] or die "$_[0]: $!"; print $fh $_[1]; close $fh }
if ($args =~ /^lambda invoke/) {
  my ($payload) = $args =~ m{file://(\S+)};
  my $sql = decode_json(slurp($payload))->{sql};
  require Everything;    # slow to load, and only this call needs it
  Everything::initEverything('development-docker');
  my $rows = $Everything::DB->getDatabaseHandle()->selectall_arrayref($sql, { Slice => {} });
  spew($ARGV[-1], encode_json({ rows => $rows, rowCount => scalar @$rows, truncated => JSON::false }));
} elsif ($args =~ /^s3 cp (\S+)/) {
  spew("$dir/job.pl", slurp($1));
} elsif ($args =~ /^ecs run-task/) {
  my ($overrides) = map { $ARGV[$_ + 1] } grep { $ARGV[$_] eq '--overrides' } 0 .. $#ARGV;
  my %env = map { $_->{name} => $_->{value} } @{ decode_json($overrides)->{containerOverrides}[0]{environment} };
  local %ENV = (%ENV, %env);
  my $out = qx($^X $dir/job.pl 2>&1);
  spew("$dir/code", $? >> 8); spew("$dir/log", $out);
  print "arn:task/abc\n";
} elsif ($args =~ /^ecs describe-services/) { print '{"subnets":["a"],"securityGroups":["b"],"assignPublicIp":"ENABLED"}';
} elsif ($args =~ /^ecs describe-task-definition/) { print "e2app\n";
} elsif ($args =~ /lastStatus/) { print "STOPPED\n";
} elsif ($args =~ /containers\[0\]\.exitCode/) { print slurp("$dir/code"), "\n";
} elsif ($args =~ /^logs/) { print encode_json({ events => [ { message => slurp("$dir/log") } ] });
}
STUB
    write_file('aws', $stub);
    rename "$dir/aws", "$bin/aws";
    chmod 0755, "$bin/aws";
    my $launch = sub {
        my ($file, @flags) = @_;
        local %ENV = (%ENV, PATH => "$bin:$ENV{PATH}", STUB_DIR => $bin, E2_SQL_BACKUP_DIR => "$dir/backups", E2_SQL_BACKUP_PAGE => 5);
        my $out = qx($ROOT/tools/aws/run-sql-change.sh $file @flags 2>&1);
        return ($? >> 8, $out);
    };
    my $copied = sub { my @f = glob "$dir/backups/*/*.jsonl"; return map { split /\n/, E2::SQLChange::read_file($_) } @f };

    reset_rows();
    my $file = write_file('launch.sql', "-- expect: 3\nDELETE FROM $T WHERE grp=2;\n");
    my ($code, $out) = $launch->($file);
    is($code, 0, 'a dry run succeeds') or diag($out);
    is(count_rows('1'), 10, 'and changes nothing');
    ok(!-d "$dir/backups", 'and copies nothing');

    ($code, $out) = $launch->($file, '--apply');
    is($code, 0, 'applying it succeeds') or diag($out);
    is(count_rows('grp=2'), 0, 'the rows are deleted');
    is_deeply([ sort map { decode_json($_)->{id} } $copied->() ], [ 10, 8, 9 ], 'after they were copied');

    ($code, $out) = $launch->($file, '--apply');
    isnt($code, 0, 'applying it again fails');
    like($out, qr/expected at least 3 row/, 'before the job is even started');

    reset_rows();
    system('rm', '-r', "$dir/backups");
    ($code, $out) = $launch->(write_file('wide.sql', "-- expect: 7\nDELETE FROM $T WHERE grp=1;\n"), '--apply');
    isnt($code, 0, 'too many rows to copy at once is refused');
    is(count_rows('1'), 10, 'and changes nothing');
    system('rm', '-r', "$dir/backups");
    ($code, $out) = $launch->(write_file('wide.sql', "-- expect: 7\n-- backup: id, grp\nDELETE FROM $T WHERE grp=1;\n"), '--apply');
    is($code, 0, 'with a key to page by, it succeeds') or diag($out);
    is(scalar(my @rows = $copied->()), 7, 'and copies every row once');

    ($code, $out) = $launch->(write_file('bad.sql', "-- expect: 3\nDELETE FROM $T WHERE grp=5;\n"));
    is($code, 1, 'the launcher passes on the job\'s failure');
};

done_testing();
