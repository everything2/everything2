#!/usr/bin/perl -w

use strict;
use warnings;

# What an account knows about itself: suspensions, cloaking, who may see when they were last here, what they've
# bookmarked and who they ignore, and where they connect from (#5075)

use lib qw(/var/libraries/lib/perl5 /var/everything/ecore);
use FindBin;
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use TestSeed;

initEverything('development-docker');

my $root = $DB->getNode('root', 'user');
my ($ann, $bob, $editor) = map { $_->{node_id} } (map { TestSeed::make_user($DB, $APP, label => "ac-$_") } qw(ann bob)), $DB->getNode('genericeditor', 'user');
my $fresh = sub { return $APP->get_blessed_node($DB->getNodeById($_[0], 'force')) };

subtest 'suspensions' => sub {
  my $member = $fresh->($ann);
  ok(!$member->is_suspended('chat'), 'not suspended');
  ok(!$member->is_suspended('no such thing'), 'nor from something nobody can be suspended from');
  ok(!$member->suspend('no such thing', $root->{node_id}), '... which nobody can be');

  ok($member->suspend('chat', $root->{node_id}), 'suspended from chat');
  my $row = $member->is_suspended('chat');
  is($row->{suspendedby_user}, $root->{node_id}, '... which says by whom');
  ok(!$member->is_suspended('vote'), '... and only from chat');
  ok(!$fresh->($bob)->is_suspended('chat'), '... and nobody else');

  $member->suspend('chat', $root->{node_id}, 300);
  is($DB->sqlSelect('COUNT(*)', 'suspension', "suspension_user=$ann"), 1, 'suspended again, there is still only one');
  my $left = Everything::Dates->epoch($member->is_suspended('chat')->{ends}) - time;
  ok($left > 290 && $left <= 300, '... for five minutes');

  $DB->sqlUpdate('suspension', { -ends => 'DATE_SUB(NOW(), INTERVAL 1 MINUTE)' }, "suspension_user=$ann");
  ok(!$member->is_suspended('chat'), 'when it has ended they are not');
  is($DB->sqlSelect('COUNT(*)', 'suspension', "suspension_user=$ann"), 0, '... and it is forgotten');

  $member->suspend('writeup', $root->{node_id});
  ok(!$member->can_publish, 'someone suspended from writing may not publish');
  $member->unsuspend('writeup');
  ok($member->can_publish, '... until it is lifted');
};

subtest 'Node Forbiddance' => sub {
  $DB->sqlInsert('nodelock', { nodelock_node => $ann, nodelock_user => $root->{node_id}, nodelock_reason => 'test' });
  ok($fresh->($ann)->is_forbidden && !$fresh->($ann)->can_publish, 'they may not publish');
  ok(!$fresh->($bob)->is_forbidden, '... others may');
  $DB->sqlDelete('nodelock', "nodelock_node=$ann");
  ok(!$fresh->($ann)->is_forbidden, '... and so may they, afterwards');
};

subtest 'when they were last here' => sub {
  my %viewer = (them => $ann, another => $bob, editor => $editor, guest => $Everything::CONF->guest_user);
  my $seen_by = sub { my $member = $fresh->($ann); return join ' ', grep { $member->shows_lasttime_to($fresh->($viewer{$_})) } sort keys %viewer };
  is($seen_by->(), 'another editor guest them', 'everybody sees it');
  my $member = $fresh->($ann);
  $member->set_vars({ %{$member->VARS}, hidelastseen => 1 });
  is($seen_by->(), 'editor them', 'or, when they have hidden it, they and editors');
};

subtest 'cloaking' => sub {
  my $member = $fresh->($ann);
  is($member->can_cloak, 0, 'a new member may not');
  $DB->sqlInsert('room', { room_id => 0, member_user => $ann, nick => $member->title });
  my $cloaked = sub { return [ $fresh->($ann)->VARS->{visible} || 0, $DB->sqlSelect('visible', 'room', "member_user=$ann") ] };
  $member->set_cloaked('yes');
  is_deeply([ map { $_ + 0 } @{$cloaked->()} ], [1, 1], 'cloaked, in their settings and in the room');
  $member->set_cloaked(0);
  is_deeply([ map { ($_ || 0) =~ /1/ ? 1 : 0 } @{$cloaked->()} ], [0, 0], '... and back');
  $DB->sqlDelete('room', "member_user=$ann");
};

subtest 'bookmarks and ignored members' => sub {
  my $bookmark = $DB->getNode('bookmark', 'linktype')->{node_id};
  my @nodes = map { $DB->getNode($_, 'usergroup')->{node_id} } ('gods', 'edev', 'Content Editors');
  $DB->sqlInsert('links', { from_node => $ann, to_node => $nodes[$_], linktype => $bookmark, food => (0, 0, 5)[$_] }) for 0 .. 2;
  is_deeply([ map { $_->{title} } @{$fresh->($ann)->bookmarks} ], [ 'edev', 'gods', 'Content Editors' ], 'as they put them, and then by title');
  is_deeply($fresh->($bob)->bookmarks, [], 'somebody with none has none');
  $DB->sqlDelete('links', "from_node=$ann AND linktype=$bookmark");

  $DB->sqlInsert('messageignore', { messageignore_id => $ann, ignore_node => $bob });
  ok($fresh->($ann)->ignores_messages_from($bob) && !$fresh->($bob)->ignores_messages_from($ann), 'ignoring goes one way');
  $DB->sqlDelete('messageignore', "messageignore_id=$ann");
};

subtest 'where they connect from' => sub {
  no warnings qw(redefine once);
  my $now = '203.0.113.7';
  my $infected = 0;
  local *Everything::ClientAddress::current = sub { return $now };
  local *Everything::ClientAddress::is_infected = sub { return $infected };
  my $logged = sub { return join ' ', sort @{$DB->{dbh}->selectcol_arrayref("SELECT iplog_ipaddy FROM iplog WHERE iplog_user=$ann")} };

  my $member = $fresh->($ann);
  $member->log_ips;
  is($logged->(), '203.0.113.7', 'noted');
  is($member->VARS->{ipaddy}, '203.0.113.7', '... and remembered in their settings');
  $member->log_ips;
  is($logged->(), '203.0.113.7', '... once');
  $now = '203.0.113.8';
  $infected = 1;
  $member->log_ips;
  $now = '203.0.113.7';
  $member->log_ips;
  is($logged->(), '203.0.113.7 203.0.113.8', '... and once a day if they go back to it');
  ok($member->VARS->{infected}, '... and one of ours to watch marks them');
  $now = '203.0.113.9';
  $APP->get_blessed_node($DB->getNode('Guest User', 'user'))->log_ips;
  ok(!$DB->sqlSelect('COUNT(*)', 'iplog', "iplog_ipaddy='203.0.113.9'"), 'a guest is not');
  $DB->sqlDelete('iplog', "iplog_user=$ann");
};

subtest 'the SQL console' => sub {
  my $member = $fresh->($ann);
  ok(!$member->has_sql_console && $APP->node_by_name('root', 'user')->has_sql_console, 'root has it, and a member does not');
  ok($member->has_sql_console('Root') && !$member->has_sql_console('rooted'), 'asked about a name');
};

END { TestSeed::cleanup($DB) if $DB }

done_testing;
