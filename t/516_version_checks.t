#!/usr/bin/perl -w
#
# A request checks that its copies of nodes are current. The ones this worker is asked for again and again
# are checked together, in one query, and a change by another worker is seen all the same.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use TestSeed;

initEverything('everything');
my $DB    = $Everything::DB;
my $cache = $DB->{cache};
END { TestSeed::cleanup($DB) if $DB }

my @ids = map { TestSeed::make_user($DB, $Everything::APP, label => "vc$_")->{node_id} } 1 .. 12;
my $rare = pop @ids;

# Another worker's change: the row and the version, not this worker's copy
my $elsewhere = sub {
  my ($id, $xp) = @_;
  $DB->{dbh}->do('UPDATE user SET experience=? WHERE user_id=?', undef, $xp, $id);
  $DB->{dbh}->do('INSERT INTO version (version_id, version) VALUES (?, 1) ON DUPLICATE KEY UPDATE version = version + 1', undef, $id);
};

# What a request that reads these reads from the version table, and their XP
my @asked;
{
  no warnings 'redefine';
  my $one  = \&Everything::NodeCache::getGlobalVersion;
  my $many = \&DBI::db::selectall_arrayref;
  *Everything::NodeCache::getGlobalVersion = sub { push @asked, 1; goto &$one };
  *DBI::db::selectall_arrayref = sub { push @asked, scalar(split /,/, $1) if $_[1] =~ /FROM version WHERE version_id IN \((.*)\)/; goto &$many };
}
my $request = sub {
  $cache->resetCache;
  @asked = ();
  return map { $DB->getNodeById($_)->{experience} // 0 } @_;
};

$cache->{asked} = {};    # what making them asked for
$request->(@ids) for 1 .. 3;
is(scalar(@asked), 1, 'nodes read by every request are checked in one query');
is($asked[0], scalar(@ids), '... for all of them');

$request->($ids[0], $rare);
is(scalar(@asked), 2, 'one read now and then is checked by itself');
is($asked[1], 1, '... and nothing else with it');

$elsewhere->($ids[3], 333);
is(($request->(@ids))[3], 333, "another worker's change is seen by the next request");
$elsewhere->($rare, 444);
is(($request->(@ids, $rare))[-1], 444, '... for any node');

# Within a request, a node changed here is read again
$request->(@ids);
$cache->removeNode($DB->getNodeById($rare));
$request->($rare, $rare);
is_deeply(\@asked, [], "one that was just loaded isn't checked: its version came with it");
$elsewhere->($rare, 445);
is(($request->($rare))[0], 445, '... and is by the next request');

$request->(@ids);
$cache->resetCache;
$DB->getNodeById($ids[0]);
$DB->{dbh}->do('UPDATE user SET experience=555 WHERE user_id=?', undef, $ids[5]);
$cache->incrementGlobalVersion({ node_id => $ids[5] });
is($DB->getNodeById($ids[5])->{experience}, 555, 'a change by this request is seen by it');

$request->(@ids);
$cache->resetCache;
$DB->getNodeById($ids[0]);
$elsewhere->($ids[6], 666);
$cache->checkAgain;
is($DB->getNodeById($ids[6])->{experience}, 666, "another worker's change is seen after a wait");

# A node with no version yet
$DB->{dbh}->do('DELETE FROM version WHERE version_id=?', undef, $ids[7]);
$request->(@ids);
is($DB->sqlSelect('version', 'version', 'version_id=?', '', [ $ids[7] ]), 1, 'a node without a version gets one');

# It doesn't go on for ever about what isn't read any more
$request->($rare) for 1 .. 500;
$request->($rare);
is_deeply(\@asked, [1], "nodes nobody reads any more aren't checked");

done_testing();
