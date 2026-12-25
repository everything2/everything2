#!/usr/bin/perl
#
# run_sql_change.pl -- runs a reviewed SQL change file against the database, safely.
#
# Launch it with tools/aws/run-sql-change.sh, which copies the rows first and then runs this
# in the VPC with the change file attached (docs/maintenance-jobs.md, "SQL changes"):
#   tools/aws/run-sql-change.sh tools/sql-changes/<file>.sql             # dry run
#   tools/aws/run-sql-change.sh tools/sql-changes/<file>.sql --apply     # makes the change
#
# A change file is SQL statements, each preceded by the number of rows it must match:
#   -- expect: 6
#   DELETE FROM document WHERE document_id IN (1, 2, 3);
#
# Everything runs in one transaction on one connection. A dry run always rolls back. With
# E2_APPLY=1 it commits only if every count is exactly as expected; a wrong count or an error
# undoes all of it.
#
# Directives (a comment line before the statement):
#   -- expect: N          rows matched (UPDATE, DELETE), inserted (INSERT) or returned (SELECT).
#                         Required. For an UPDATE it counts matching rows, changed or not.
#   -- batch: N           for one very large UPDATE or DELETE, alone in its file: N rows at a
#                         time, each batch committed on its own, so the site isn't held up. A
#                         run that stops partway keeps its finished batches; E2_RESUME=1 (or
#                         --resume) then accepts fewer rows than expected.
#   -- backup: key, col   columns to copy beforehand instead of all of them. The first must be
#                         a unique key. Needed for the user table and for very large changes.
#
# Refused: anything but SELECT, INSERT, UPDATE and DELETE (schema changes can't be rolled
# back), UPDATE or DELETE without a WHERE or on more than one table, writing user.lasttime,
# inserting accounts, and tables without transactions.
#
# Env: E2_APPLY=1, E2_RESUME=1, E2_SQL_FILE (read this file instead of the attached one).
# On your own machine, without a database:
#   run_sql_change.pl --check <file>    only validate the file
#   run_sql_change.pl --plan <file>     the rows to copy beforehand, as JSON (for the launcher)
#
# It prints statements and row counts, never the contents of rows.
#
package E2::SQLChange;

use strict;
use warnings;

my @NEVER_COPY = qw(passwd salt user_salt validationkey session_id);

# Reads a change file into a list of statements, or dies saying what's wrong with it.
sub parse {
  my ($text) = @_;
  my (@changes, %next);
  my ($sql, $masked, $line, $start) = ('', '', 1, 1);

  my $finish = sub {
    s/\A\s+|\s+\z//g for ($sql, $masked);
    if (length $sql) {
      push @changes, _check({ sql => $sql, masked => $masked, line => $start, %next });
      %next = ();
    }
    ($sql, $masked) = ('', '');
  };

  while ($text =~ /\G(
      --(?=\s|\z)[^\n]*                 # comment
    | '(?:[^'\\]|\\.|'')*'              # strings
    | "(?:[^"\\]|\\.|"")*"
    | `[^`]*`
    | .
  )/gcsx) {
    my $token = $1;
    my $blank = $sql !~ /\S/;
    if ($token =~ /\A--/) {
      if ($token =~ /\A--\s*(expect|batch|backup)\s*:\s*(.*?)\s*\z/) {
        my ($name, $value) = ($1, $2);
        die "line $line: put \"$name\" before the statement, not inside it\n" unless $blank;
        die "line $line: \"$name\" is given twice\n" if exists $next{$name};
        $next{$name} = $value;
      }
      # A space, so a comment can't join two words.
      $sql .= ' '; $masked .= ' ';
    } elsif ($token eq ';') {
      $finish->();
    } else {
      $start = $line if $blank && $token =~ /\S/;
      die "line $line: a quote isn't closed\n" if $token =~ /\A['"`]\z/;
      $sql .= $token;
      # Same length with the text of strings hidden, so positions match and words in a string
      # aren't mistaken for SQL.
      $masked .= $token =~ /\A['"]/ ? '?' x length $token : $token;
    }
    $line += ($token =~ tr/\n//);
  }
  die "line $start: the last statement doesn't end with a semicolon\n" if $sql =~ /\S/;
  die "line $line: a directive has no statement after it\n" if %next;
  die "there are no statements\n" unless @changes;
  die "line $_->{line}: a batched statement must be the only one in its file\n"
    for grep { $_->{batch} && @changes > 1 } @changes;
  return @changes;
}

# Validates one statement and works out its table and WHERE.
sub _check {
  my ($c) = @_;
  my $bad = sub { die "line $c->{line}: $_[0]\n" };
  my $m = $c->{masked};

  $bad->('say how many rows it must match, with "-- expect: N" on the line before') unless defined $c->{expect};
  $bad->('"expect" must be a whole number') unless $c->{expect} =~ /\A\d+\z/;
  $bad->('"batch" must be a whole number above 0') if defined $c->{batch} && $c->{batch} !~ /\A[1-9]\d*\z/;
  $bad->('only "-- " comments are allowed') if $m =~ m{/\*|\#};

  ($c->{verb}) = $m =~ /\A(\w+)/;
  $c->{verb} = uc($c->{verb} // '');
  $bad->("$c->{verb} isn't allowed, only SELECT, INSERT, UPDATE and DELETE")
    unless $c->{verb} =~ /\A(?:SELECT|INSERT|UPDATE|DELETE)\z/;
  $bad->('reading or writing files isn\'t allowed') if $m =~ /\bINTO\s+(?:OUTFILE|DUMPFILE)\b|\bLOAD_FILE\s*\(/i;
  $bad->('"batch" only works for UPDATE and DELETE') if $c->{batch} && $c->{verb} !~ /\A(?:UPDATE|DELETE)\z/;

  if ($c->{verb} eq 'INSERT') {
    $bad->('INSERT must start with "INSERT INTO <table>"') unless $m =~ /\AINSERT\s+INTO\s+`?(\w+)`?/i;
    $c->{table} = $1;
    $bad->('accounts can\'t be inserted this way') if lc $c->{table} eq 'user';
    $bad->('INSERT ... ON DUPLICATE KEY UPDATE isn\'t allowed: its row count can\'t be checked')
      if $m =~ /\bON\s+DUPLICATE\s+KEY\b/i;
  } elsif ($c->{verb} =~ /\A(?:UPDATE|DELETE)\z/) {
    my $name = qr/`?(\w+)`?/;
    my $head = $c->{verb} eq 'UPDATE' ? qr/\AUPDATE\s+$name\s+SET\b/i : qr/\ADELETE\s+FROM\s+$name(?=\s|\z)/i;
    $bad->("$c->{verb} must name exactly one table, with no alias (use a subquery to look at others)")
      unless $m =~ $head;
    $c->{table} = $1;
    my %at = _clauses($m);
    $bad->("$c->{verb} must have a WHERE") unless defined $at{WHERE};
    $bad->("$c->{verb} can't have an ORDER BY or LIMIT") if defined $at{ORDER} || defined $at{LIMIT};
    $bad->('DELETE must be "DELETE FROM <table> WHERE ..."')
      if $c->{verb} eq 'DELETE' && substr($m, 0, $at{WHERE}) !~ /\ADELETE\s+FROM\s+`?\w+`?\s+\z/i;
    $c->{where} = substr $c->{sql}, $at{WHERE} + length 'WHERE';
    s/\A\s+|\s+\z//g for $c->{where};
    $bad->('user.lasttime must never be written')
      if $c->{verb} eq 'UPDATE' && substr($m, 0, $at{WHERE}) =~ /\blasttime\b/i;
    _check_backup($c, $bad);
  }
  $bad->('"backup" only works for UPDATE and DELETE') if defined $c->{backup} && !defined $c->{where};
  delete $c->{masked};
  return $c;
}

sub _check_backup {
  my ($c, $bad) = @_;
  my @cols = split /\s*,\s*/, $c->{backup} // '';
  $bad->('"backup" must be a list of column names') if defined $c->{backup} && (!@cols || grep { !/\A\w+\z/ } @cols);
  if (lc $c->{table} eq 'user') {
    $bad->('for the user table, list the columns to copy with "-- backup: user_id, ..."') unless @cols;
    for my $col (@cols) {
      $bad->("$col must not be copied") if grep { $_ eq lc $col } @NEVER_COPY;
    }
  }
  $c->{columns} = \@cols;
  return;
}

# Where the clauses that aren't inside parentheses start.
sub _clauses {
  my ($masked) = @_;
  my ($depth, %at) = (0);
  while ($masked =~ /(`[^`]*`|\(|\)|\b(?:WHERE|LIMIT|ORDER(?=\s+BY\b))\b)/gi) {
    my $token = uc $1;
    if    ($token eq '(') { $depth++ }
    elsif ($token eq ')') { $depth-- }
    elsif ($token !~ /\A`/ && !$depth) { $at{$token} //= pos($masked) - length $token }
  }
  return %at;
}

# What the launcher copies before the change: the rows each UPDATE and DELETE matches.
sub plan {
  return [ map { {
    table   => $_->{table},
    where   => $_->{where},
    columns => (@{ $_->{columns} } ? join(', ', @{ $_->{columns} }) : '*'),
    key     => ($_->{columns}[0] // ''),
    expect  => 0 + $_->{expect},
  } } grep { defined $_->{where} } @_ ];
}

sub say_line { print '[run_sql_change] ', @_, "\n"; return; }

sub label {
  my ($c) = @_;
  (my $text = $c->{sql}) =~ s/\s+/ /g;
  return length $text > 160 ? substr($text, 0, 157) . '...' : $text;
}

# Runs the statements. Returns 1 if the counts were right (and, with apply, they're committed).
sub run {
  my ($dbh, $changes, %opt) = @_;
  # A dropped connection must be an error: reconnecting would lose the transaction.
  $dbh->{mysql_auto_reconnect} = 0;
  local $dbh->{RaiseError} = 1;
  local $dbh->{PrintError} = 0;
  # Values that don't fit are errors, and don't sit waiting on a row the site has locked.
  $dbh->do(q{SET SESSION sql_mode = CONCAT(@@sql_mode, ',STRICT_TRANS_TABLES')});
  $dbh->do('SET SESSION innodb_lock_wait_timeout = 10');

  my %engine = map { lc $_->[0] => $_->[1] } @{ $dbh->selectall_arrayref(
    'SELECT table_name, engine FROM information_schema.tables WHERE table_schema = DATABASE()') };
  for my $c (grep { $_->{table} } @$changes) {
    my $engine = $engine{ lc $c->{table} };
    if (($engine // '') ne 'InnoDB') {
      say_line("line $c->{line}: ", defined $engine ? "$c->{table} can't be rolled back (it uses $engine)" : "there is no table $c->{table}");
      return 0;
    }
  }
  return _run_batched($dbh, $changes->[0], %opt) if $changes->[0]{batch};

  my $ok = 1;
  $dbh->begin_work;
  my $ran = eval {
    for my $c (@$changes) {
      my $rows;
      if ($c->{verb} eq 'SELECT') {
        my $sth = $dbh->prepare($c->{sql});
        $sth->execute;
        $rows = 0;
        $rows++ while $sth->fetchrow_arrayref;
      } else {
        $rows = 0 + $dbh->do($c->{sql});
      }
      my $right = $rows == $c->{expect};
      $ok = 0 unless $right;
      say_line(sprintf '%-5s expected %d, got %d: %s', $right ? 'ok' : 'WRONG', $c->{expect}, $rows, label($c));
    }
    1;
  };
  if (!$ran) {
    my $error = $@ || 'unknown error';
    eval { $dbh->rollback; 1 } or say_line('the connection was lost, so the database undoes the transaction itself');
    chomp $error;
    say_line("error: $error");
    say_line('nothing was changed');
    return 0;
  }
  if ($ok && $opt{apply}) {
    $dbh->commit;
    say_line('committed: ', scalar(@$changes), ' statement(s)');
    return 1;
  }
  $dbh->rollback;
  say_line($ok ? 'every count is right. Dry run: nothing was changed' : 'the counts are wrong, so nothing was changed');
  return $ok;
}

sub _run_batched {
  my ($dbh, $c, %opt) = @_;
  my $count = sub { return $dbh->selectrow_array("SELECT COUNT(*) FROM `$c->{table}` WHERE $c->{where}") };
  my $done = 0;
  my $ran = eval {
    my $total = $count->();
    my $right = $total == $c->{expect} || ($opt{resume} && $total < $c->{expect});
    say_line(sprintf '%-5s expected %d, got %d: %s', $right ? 'ok' : 'WRONG', $c->{expect}, $total, label($c));
    if (!$right) {
      say_line('nothing was changed');
      say_line('if an earlier run stopped partway, --resume accepts fewer rows') if $total < $c->{expect};
      return 0;
    }
    while ($done < $total) {
      my $left = $total - $done;
      my $size = $left < $c->{batch} ? $left : $c->{batch};
      $dbh->begin_work;
      my $rows = 0 + $dbh->do("$c->{sql} LIMIT $size");
      # The first batch shows whether changed rows stop matching. If they don't, every batch
      # would change the same rows again.
      my $problem = $rows != $size ? "a batch of $size matched $rows rows"
        : !$done && $count->() != $total - $rows ? 'changed rows still match the WHERE, so it can\'t run in batches'
        : undef;
      if ($problem || !$opt{apply}) {
        $dbh->rollback;
        say_line($problem ? "$problem. Rows changed before that: $done" : "tried one batch of $rows. Dry run: nothing was changed");
        return $problem ? 0 : 1;
      }
      $dbh->commit;
      $done += $rows;
      say_line("committed $done of $total");
      select undef, undef, undef, 0.2;    # leave room for the site's own writes
    }
    say_line('nothing left to change') unless $total;
    1;
  };
  if (!defined $ran) {
    my $error = $@ || 'unknown error';
    eval { $dbh->rollback; 1 } unless $dbh->{AutoCommit};
    chomp $error;
    say_line("error: $error");
    say_line("rows changed before that: $done", $done ? ' (run it again with --resume for the rest)' : '');
    return 0;
  }
  return $ran;
}

# The database handle expects characters, not the file's UTF-8 bytes.
sub decoded {
  my $text = shift // '';
  utf8::decode($text) or die "the file isn't valid UTF-8\n";
  return $text;
}

sub read_file {
  my ($path) = @_;
  open my $fh, '<', $path or die "can't read $path: $!\n";
  local $/ = undef;
  my $text = <$fh>;
  close $fh;
  return decoded($text);
}

sub main {
  my ($mode, $file) = @ARGV;
  if ($mode) {
    die "usage: run_sql_change.pl --check|--plan <file>\n" unless $mode =~ /\A--(?:check|plan)\z/ && defined $file;
    my @changes = eval { parse(read_file($file)) } or do { print STDERR "$file: $@"; return 1 };
    if ($mode eq '--plan') {
      require JSON::PP;
      print JSON::PP->new->canonical->encode(plan(@changes)), "\n";
    } else {
      print "$file: ", scalar(@changes), " statement(s), ready to run\n";
    }
    return 0;
  }

  my @changes = eval {
    no warnings 'once';    # DATA is only there in a launched copy
    parse($ENV{E2_SQL_FILE} ? read_file($ENV{E2_SQL_FILE}) : decoded(do { local $/ = undef; <main::DATA> }));
  } or do { print "[run_sql_change] not run: $@"; return 1 };

  # lib.pm rather than @INC, which would miss the compiled modules' folder (DBI's)
  require lib;
  lib->import('/var/everything/ecore', '/var/libraries/lib/perl5');
  require Everything;
  Everything::initEverything('everything');
  my $dbh = do { no warnings 'once'; $Everything::DB }->getDatabaseHandle();
  say_line(($ENV{E2_APPLY} ? 'applying' : 'dry run of'), ' ', $ENV{E2_SQL_NAME} // $ENV{E2_SQL_FILE} // 'the attached change');
  return run($dbh, \@changes, apply => $ENV{E2_APPLY} ? 1 : 0, resume => $ENV{E2_RESUME} ? 1 : 0) ? 0 : 1;
}

package main;

$| = 1;
binmode STDOUT, ':encoding(UTF-8)' unless caller;
exit E2::SQLChange::main() unless caller;

1;
