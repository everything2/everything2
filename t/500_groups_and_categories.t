#!/usr/bin/perl -w

use strict;
use warnings;

# What e2nodes, categories, usergroups and discussions know about themselves (#5074)

use lib qw(/var/libraries/lib/perl5 /var/everything/ecore);
use FindBin;
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use TestSeed;

initEverything('development-docker');

my $stamp = 'groups ' . time . " $$";
my $root = $DB->getNode('root', 'user');
my ($ann, $bob, $cat) = map { TestSeed::make_user($DB, $APP, label => "gc-$_") } qw(ann bob cat);
my @made;

sub make
{
  my ($title, $type, $author, $fields) = @_;
  my $id = $DB->insertNode($title, $type, $author, $fields || {}, 1) or die "no $type";
  unshift @made, $id;
  return $id;
}
my $fresh = sub { return $APP->get_blessed_node($DB->getNodeById($_[0], 'force')) };
my $writeup = sub {
  my ($e2node, $author, $published) = @_;
  my $id = make("$stamp loose", 'writeup', $DB->getNodeById($author->{node_id}), { doctext => 'Text.', parent_e2node => $e2node,
    wrtype_writeuptype => $DB->getNode('idea', 'writeuptype')->{node_id}, publishtime => $published });
  $DB->insertIntoNodegroup($DB->getNodeById($e2node, 'force'), -1, $id);
  return $id;
};

subtest 'putting an e2node right' => sub {
  my $id = make("$stamp e2node", 'e2node', $root);
  my $late  = $writeup->($id, $ann, '2026-02-02 00:00:00');
  my $early = $writeup->($id, $bob, '2026-01-01 00:00:00');
  my $stray = make("$stamp stray", 'document', $root);
  $DB->insertIntoNodegroup($DB->getNodeById($id, 'force'), -1, $stray);
  my $parent_node = $DB->getNode('parent_node', 'linktype')->{node_id};
  $DB->sqlInsert('links', { from_node => $early, to_node => $id, linktype => $parent_node });

  $fresh->($id)->repair('keep the order');
  my $e2node = $fresh->($id);
  is_deeply($e2node->writeup_order, [$late, $early], 'only its writeups are left in it, in the order they were');
  is($fresh->($early)->title, "$stamp e2node (idea)", '... titled after it');
  ok(!$DB->sqlSelect('COUNT(*)', 'links', "from_node=$early AND linktype=$parent_node"), '... and not linked as drafts of it');

  $e2node->repair;
  is_deeply($fresh->($id)->writeup_order, [$early, $late], 'or in the usual order');

  my $row = $DB->getNodeById($id, 'force');
  $row->{orderlock_user} = $root->{node_id};
  $DB->updateNode($row, -1);
  $APP->get_blessed_node($row)->reorder($APP->get_blessed_node($root), [$late, $early], 'Test');
  $fresh->($id)->repair;
  is_deeply($fresh->($id)->writeup_order, [$late, $early], 'which leaves a locked order alone');
};

subtest 'maintenance e2nodes and nodeshells' => sub {
  my $e2node = make("$stamp maintenance", 'e2node', $root);
  my $there = $writeup->($e2node, $ann, '2026-01-01 00:00:00');
  is_deeply($fresh->($ann->{node_id})->maintenance_writeups, [], 'no writeups in maintenance e2nodes');
  ok(!$APP->node_by_id($e2node)->is_maintenance, 'this is not one');
  local $Everything::CONF->{maintenance_nodes} = [$e2node];
  ok($APP->node_by_id($e2node)->is_maintenance, 'now it is');
  is_deeply($fresh->($ann->{node_id})->maintenance_writeups, [$there], '... so the writeup there is in one');
  is_deeply($fresh->($bob->{node_id})->maintenance_writeups, [], "... and it's nobody else's");

  my @shells = map { make("$stamp shell $_", 'e2node', $root) } qw(b a);
  $DB->sqlUpdate('e2node', { createdby_user => $cat->{node_id} }, "e2node_id IN ($e2node, " . join(',', @shells) . ')');
  is_deeply([ map { $_->{title} } @{$fresh->($cat->{node_id})->nodeshells} ], [ "$stamp shell a", "$stamp shell b" ],
    'nodeshells are the empty ones they created, by title');
};

subtest 'places in a category' => sub {
  my $linktype = $DB->getNode('category', 'linktype')->{node_id};
  my $category = make("$stamp category", 'category', $DB->getNodeById($ann->{node_id}));
  my @entries = map { make("$stamp entry $_", 'e2node', $root) } 1 .. 3;
  $DB->sqlInsert('links', { from_node => $category, to_node => $entries[$_], linktype => $linktype, food => 10 * $_ }) for 0 .. 2;
  my $in = sub { return $APP->node_by_id($_[0])->categories->[0] };

  my $first = $in->($entries[0]);
  is_deeply([ @$first{qw(title author_username is_public position total prev_node)} ],
    [ "$stamp category", $ann->{title}, 0, 1, 3, undef ], 'the first entry');
  is_deeply($first->{next_node}, { node_id => $entries[1], title => "$stamp entry 2", type => 'e2node' }, '... and what is next');
  my $middle = $in->($entries[1]);
  is_deeply([ map { $middle->{$_}{node_id} } qw(prev_node next_node) ], [ @entries[0, 2] ], 'the middle one has both');
  my $last = $in->($entries[2]);
  ok($last->{prev_node} && !$last->{next_node} && $last->{position} == 3, 'the last has nothing next');
  is_deeply($APP->node_by_id($category)->categories, [], 'and something in none has none');
};

subtest 'usergroups' => sub {
  my $inner = make("$stamp inner", 'usergroup', $root);
  my $outer = make("$stamp outer", 'usergroup', $root);
  $DB->insertIntoNodegroup($DB->getNodeById($inner, 'force'), -1, $_->{node_id}) for $ann, $bob;
  $DB->insertIntoNodegroup($DB->getNodeById($outer, 'force'), -1, $_) for $inner, $bob->{node_id}, $cat->{node_id};
  is_deeply([ sort $fresh->($outer)->member_ids ], [ sort map { $_->{node_id} } $ann, $bob, $cat ],
    'its members are the users in it and in the groups in it, each once');

  # One of them can be read by its author only
  my $public  = make("$stamp public", 'document', $root);
  my $private = make("$stamp private", 'draft', $DB->getNodeById($ann->{node_id}),
    { publication_status => $DB->getNode('private', 'publication_status')->{node_id} });
  my $gone    = make("$stamp gone", 'document', $root);
  my $minute = 0;
  $DB->sqlInsert('weblog', { weblog_id => $outer, to_node => $_, linkedby_user => $root->{node_id},
    removedby_user => $_ == $gone ? $root->{node_id} : 0, linkedtime => '2026-01-01 00:0' . $minute++ . ':00' }) for $public, $private, $gone;
  my $sees = sub { return [ map { $_->{node}->node_id } @{$fresh->($outer)->weblog($fresh->($_[0]{node_id}), $_[1] || 5)} ] };
  is_deeply($sees->($ann), [$private, $public], 'what was posted to it, newest first and without what was taken down');
  is_deeply($sees->($bob), [$public], '... or what they may not read');
  is_deeply($sees->($ann, 1), [$private], '... as many as asked for');
  is($fresh->($outer)->weblog($fresh->($bob->{node_id}), 1)->[0]{linkedby}->title, 'root', '... and who posted it');

  my $nodelet = $fresh->($bob->{node_id})->usergroup_writeups;
  is_deeply([ sort map { $_->{node_id} } @{$nodelet->{availableGroups}} ], [ sort $inner, $outer ], 'the nodelet offers the groups they are in');
  is($nodelet->{currentGroup}{node_id}, $nodelet->{availableGroups}[0]{node_id}, '... and shows the first');
  $nodelet = $fresh->($bob->{node_id})->usergroup_writeups($APP->node_by_id($outer));
  is_deeply($nodelet->{writeups}, [ { node_id => $public, title => "$stamp public" } ], '... or the one asked for');
  $nodelet = $fresh->($cat->{node_id})->usergroup_writeups($APP->node_by_id($inner));
  is($nodelet->{availableGroups}[0]{node_id}, $inner, "... which it lists even if they aren't in it");
  $DB->sqlDelete('weblog', "weblog_id=$outer");
};

subtest 'replies to replies' => sub {
  my $debate = make("$stamp debate", 'debate', $root, { doctext => 'Topic', restricted => 0 });
  my $reply  = make("$stamp reply", 'debatecomment', $root, { doctext => 'One', root_debatecomment => $debate, parent_debatecomment => $debate });
  my $nested = make("$stamp nested", 'debatecomment', $root, { doctext => 'Two', root_debatecomment => $debate, parent_debatecomment => $reply });
  $DB->insertIntoNodegroup($DB->getNodeById($debate, 'force'), -1, $reply);
  $DB->insertIntoNodegroup($DB->getNodeById($reply, 'force'), -1, $nested);
  is_deeply([ $fresh->($debate)->reply_ids ], [ $reply, $nested ], 'a discussion knows all of them');
  is_deeply([ $fresh->($nested)->reply_ids ], [], 'and the last reply has none');
};

END
{
  if (@made)
  {
    my $ids = join ',', @made;
    $DB->sqlDelete('links', "from_node IN ($ids) OR to_node IN ($ids)");
    foreach my $id (@made) { my $node = $DB->getNodeById($id, 'force'); $DB->nukeNode($node, -1, 1, 1) if $node }
    TestSeed::cleanup($DB);
  }
}

done_testing;
