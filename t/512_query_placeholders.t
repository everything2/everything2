#!/usr/bin/perl
# Every SQL helper takes values for '?' placeholders as its last argument, and the calls that
# don't use them work as before.
use strict;
use warnings;
use utf8;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;

initEverything 'everything';

my $table = "placeholders_$$";
$DB->getDatabaseHandle->do("CREATE TEMPORARY TABLE $table (id INT PRIMARY KEY, word VARCHAR(80), note VARCHAR(80)) CHARSET utf8mb4");

my $awkward = q{it's 100% "fine" \\ isn't it? naïve → yes};
$DB->sqlInsert($table, { id => 1, word => 'plain', note => 'what? me?' });
$DB->sqlInsert($table, { id => 2, word => $awkward, note => undef });
$DB->sqlInsert($table, { id => 3, word => 'last',  note => 'kept' });

is($DB->sqlSelect('id', $table, 'word=?', '', [$awkward]), 2, 'sqlSelect');
is_deeply($DB->sqlSelectHashref('*', $table, 'word=? AND id=?', '', [$awkward, 2]),
  { id => 2, word => $awkward, note => undef }, 'sqlSelectHashref');
is($DB->sqlSelectHashref('*', $table, 'word=?', '', ["x' OR '1'='1"]), undef, 'a value is only ever a value');
is_deeply($DB->sqlSelectMany('id', $table, 'id>?', 'ORDER BY id LIMIT ?', [1, 1])->fetchall_arrayref, [[2]],
  'sqlSelectMany, in the last part of the query too');

is($DB->sqlUpdate($table, { note => 'is it? yes', -word => 'UPPER(word)' }, 'word=? AND id<?', ['plain', 3]), 1, 'sqlUpdate changes the one row');
is_deeply($DB->sqlSelectHashref('*', $table, 'id=1'), { id => 1, word => 'PLAIN', note => 'is it? yes' },
  '... to the right values, question marks and all');
is($DB->sqlSelect('note', $table, 'id=3'), 'kept', '... and no other');
is($DB->sqlUpdate($table, { note => 'what? again' }, "word='last'"), 1, 'sqlUpdate without them');
is($DB->sqlSelect('note', $table, 'id=3'), 'what? again', '... works as before');

is($DB->sqlDelete($table, 'word=?', [$awkward]), 1, 'sqlDelete removes the one row');
is($DB->sqlSelect('COUNT(*)', $table), 2, '... and no other');
is($DB->sqlDelete($table, "note='what? again'"), 1, 'sqlDelete without them works as before');
ok(!$DB->sqlDelete($table, '', [1]), 'sqlDelete still needs to be told which rows');
is($DB->sqlSelect('COUNT(*)', $table), 1, '... so nothing went');

is($DB->executeQuery("DELETE FROM $table WHERE id=?", [1]), 1, 'executeQuery');

done_testing;
