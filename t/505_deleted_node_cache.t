#!/usr/bin/perl
use strict;
use warnings;

# Deleting a node: another worker that loads it while it's being deleted doesn't go on showing it (#5081)

use lib '/var/everything/ecore', '/var/libraries/lib/perl5';
use Test::More;
use Everything;

initEverything('everything');
plan skip_all => 'development only' unless $Everything::CONF->is_development;

my $root = $DB->getNode('root', 'user');
my $id = $DB->insertNode("deleted while it is read $$", 'document', $root, {});
ok($id, 'there is a document');
my $node = $DB->getNodeById($id, 'force');

# The other worker reads its version just before each row goes, as it would to load the node
my $cache = $DB->getCache;
my $seen;
my $deletes = \&Everything::NodeBase::executeQuery;
{
  no warnings 'redefine';
  local *Everything::NodeBase::executeQuery = sub {
    my ($db, $sql) = @_;
    $seen = $cache->peekGlobalVersion($id) if $sql =~ /^DELETE FROM node WHERE/;
    return $deletes->(@_);
  };
  ok($DB->nukeNode($node, $root, 1), 'it is deleted');
}

ok($seen, 'another worker loaded it first');
cmp_ok($cache->peekGlobalVersion($id), '>', $seen, '... and is told that its copy is out of date');
is($DB->getNodeById($id), undef, 'it is gone');

$DB->sqlDelete('version', "version_id=$id");
done_testing;
