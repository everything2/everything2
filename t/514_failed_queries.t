#!/usr/bin/perl
# A query that fails stops what asked for it, on the site as in development, and a write the
# database refuses because of a deadlock is tried again.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;
use Everything::Configuration;

initEverything 'everything';
my $dbh = $DB->getDatabaseHandle;
local $SIG{__WARN__} = sub { };    # what it logs about the ones that fail

ok($dbh->{RaiseError}, 'errors are raised');
foreach my $case ([undef, 1], [1, 1], [0, 0]) {
  my ($set, $want) = @$case;
  local $ENV{E2_STOP_ON_QUERY_ERROR} = $set;
  delete local $ENV{E2_STOP_ON_QUERY_ERROR} unless defined $set;
  is(Everything::Configuration->new(environment => 'production')->stop_on_query_error, $want,
    'in production, with the variable ' . ($set // 'not set'));
}

my $table = "failed_queries_$$";
$dbh->do("CREATE TEMPORARY TABLE $table (id INT PRIMARY KEY)");
ok(!eval { $DB->sqlSelect('nothing', $table); 1 }, 'a query that fails stops there');
like($@, qr/Unknown column/, '... and says why');
ok(!eval { $DB->sqlInsert($table, { nothing => 1 }); 1 }, 'so does a write');
like($@, qr/Unknown column/, '... and says why');
ok($DB->sqlInsert($table, { id => 1 }), 'one that works is as before');
ok($DB->sqlDelete($table, 'id=5'), 'one that finds no rows has not failed');

# The database refuses the first so many writes, as it does the one it picks in a deadlock
sub refusing {
  my ($refuse, $error, $do) = @_;
  my $real = \&DBI::db::do;
  my $asked = 0;
  no warnings 'redefine';
  local *DBI::db::do = sub {
    my ($handle, @query) = @_;
    return $real->($handle, @query) if ++$asked > $refuse;
    return $real->($handle, "SIGNAL SQLSTATE '40001' SET MYSQL_ERRNO = $error, MESSAGE_TEXT = 'Refused'");
  };
  my $done = eval { $do->() };
  return ($done, $asked, $@);
}
sub rows { return $DB->sqlSelect('COUNT(*)', $table) }

foreach my $raise (1, 0) {
  local $dbh->{RaiseError} = $raise;
  $DB->sqlDelete($table, 'id>1');
  my ($done, $asked, $error) = refusing(2, 1213, sub { $DB->sqlInsert($table, { id => 2 }) });
  is($asked, 3, "raise $raise: refused twice, it's tried a third time");
  is(rows(), 2, '... and the row is there');

  ($done, $asked, $error) = refusing(9, 1213, sub { $DB->sqlInsert($table, { id => 3 }) });
  is($asked, 3, '... and no more than that');
  ok(!$done, '... which says so');
  is(!!$error, !!$raise, '... the way it was told to');

  (undef, $asked) = refusing(1, 1064, sub { $DB->sqlInsert($table, { id => 4 }) });
  is($asked, 1, 'any other error is not tried again');

  $dbh->begin_work;
  (undef, $asked) = refusing(1, 1213, sub { $DB->sqlInsert($table, { id => 5 }) });
  is($asked, 1, 'nor is part of a transaction');
  $dbh->rollback;
}

done_testing;
