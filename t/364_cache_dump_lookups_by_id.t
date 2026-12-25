#!/usr/bin/perl -w
#
# The cache dump's _by_id row counts every lookup by id, found or not, so its hit rate means
# something (#4373). It used to count only the misses and always showed 0%.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;

my $id = $DB->getNode('normaluser9', 'user')->{node_id};
my $cache = $DB->getCache;
# How the counts in a row change while the code runs
sub counted {
    my ($row, $code) = @_;
    my $now = sub { my $s = $cache->getStats; return map { $s->{$_}{$row} || 0 } qw(hits misses stale) };
    my @before = $now->();
    $code->();
    my @after = $now->();
    return [ map { $after[$_] - $before[$_] } 0 .. 2 ];
}

$DB->getNodeById($id);    # its type and the like are cached now too
$cache->removeNode($DB->getNodeById($id));
is(counted('_by_id', sub { $DB->getNodeById($id) })->[1], 1, 'not cached: a miss');
is_deeply(counted('_by_id', sub { $DB->getNodeById($id) for 1 .. 3 }), [ 3, 0, 0 ], 'cached: three hits');
is_deeply(counted('user', sub { $DB->getNodeById($id) for 1 .. 3 }), [ 0, 0, 0 ],
    "none of them in the type's row, which is for lookups by title");
is_deeply(counted('user', sub { $DB->getNode('normaluser9', 'user') }), [ 1, 0, 0 ], 'where a lookup by title counts');

$cache->{version}{$id} = -1;    # as if another worker had changed it
delete $cache->{verified}{$id};
is(counted('_by_id', sub { $DB->getNodeById($id) })->[2], 1, 'cached but changed elsewhere: stale');

require Everything::Page::cache_dump;
{
    package CacheDumpRequest;
    sub new  { return bless { user => $_[1] }, $_[0] }
    sub user { return $_[0]{user} }
}
$DB->getNodeById($id) for 1 .. 5;
my $data = Everything::Page::cache_dump->new->buildReactData(CacheDumpRequest->new($APP->node_by_name('root', 'user')));
my ($row) = grep { $_->{type} eq '_by_id' } @{ $data->{perf_stats} };
ok($row, 'the page has a _by_id row');
cmp_ok($row->{hit_rate}, '>', 0, "with a hit rate ($row->{hit_rate}%)");

done_testing();
