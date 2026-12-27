#!/usr/bin/perl -w

# Everyday things members do, asked through the real app: reordering and leaving a usergroup, talking in
# the chatterbox, a bot's sent messages, hidden writeups in Writeup Tools, votes left, public categories.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use TestRoute;
use TestSeed;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my @made;
END {
    if ($DB) {
        $DB->nukeNode($_, -1, 0, 1) for grep { $_ } map { $DB->getNodeById($_) } @made;
        TestSeed::cleanup($DB);
    }
}

my %who = map { $_ => TestSeed::make_user($DB, $APP, label => "mf-$_", password => 'blah') } qw(owner alice bob carol);
my $editor = $DB->getNode('genericeditor', 'user');
my $admin  = $DB->getNode('e2e_admin', 'user');
sub fresh { return $DB->getNodeById(ref $_[0] ? $_[0]{node_id} : $_[0], 'force'); }

subtest 'a usergroup' => sub {
    push @made, my $id = $DB->insertNode("mf group $$", 'usergroup', $admin, {});
    $DB->insertIntoNodegroup(fresh($id), -1, [ map { fresh($who{$_}) } qw(owner alice bob) ]);
    $APP->setParameter(fresh($id), -1, 'usergroup_owner', $who{owner}{node_id});
    my $members = sub { join ' ', map { my $n = $_; grep { $who{$_}{node_id} == $n } keys %who } @{ fresh($id)->{group} } };
    my $reorder = sub { $route->post($admin, "/api/usergroups/$id/action/reorder", [ map { 0 + $who{$_}{node_id} } @_ ]) };
    is($members->(), 'owner alice bob', 'three members');

    ok($reorder->(qw(bob owner alice))->{success}, 'an admin puts them in another order');
    is($members->(), 'bob owner alice', '  and there they are');
    $DB->insertIntoNodegroup(fresh($id), -1, [ fresh($who{carol}) ]);
    like($reorder->(qw(alice bob owner))->{error}, qr/members have changed/, 'a list from before someone joined is refused');
    like($reorder->(qw(alice bob owner owner))->{error}, qr/members have changed/, '  and so is one with someone twice');
    is($members->(), 'bob owner alice carol', '  and nobody is lost');

    like($route->post($who{owner}, "/api/usergroups/$id/action/leave", {})->{error}, qr/Transfer ownership first/, 'the owner stays until someone else owns it');
    ok($route->post($who{carol}, "/api/usergroups/$id/action/leave", {})->{success}, 'a member can leave');
    is($members->(), 'bob owner alice', '  and only they are gone');
};

subtest 'the chatterbox' => sub {
    my $say = sub { $route->post($who{alice}, '/api/chatter/create', { message => $_[0] }) };
    ok($say->('hello')->{success} && $say->('0')->{success}, '0 is something to say');
    ok($say->('')->{error}, '  and nothing is not');
    my $r = $say->("/msg {$who{bob}{title} nobodycalledthis} hello");
    is($r->{warning}, 'Message sent, but recipient not found: nobodycalledthis', 'a mistyped name is called that');
    $DB->sqlInsert('messageignore', { messageignore_id => $who{bob}{node_id}, ignore_node => $who{alice}{node_id} });
    $r = $say->("/msg {$who{bob}{title} $who{carol}{title}} hello again");
    is($r->{warning}, 'Message sent, but 1 user is blocking you', '  and a block a block');
    $DB->sqlDelete('messageignore', "messageignore_id=$who{bob}{node_id}");
    $DB->sqlDelete('message', "author_user=$who{alice}{node_id}");
    $DB->sqlDelete('message_outbox', "author_user=$who{alice}{node_id}");
};

subtest 'the room someone is in' => sub {
    push @made, my $room = $DB->insertNode("mf room $$", 'room', $admin, {});
    is(join(' ', @{ $route->get($who{bob}, '/api/chatroom/') }{qw(currentRoomId room_name)}), '0 outside', 'outside at first');
    ok($route->post($who{bob}, '/api/chatroom/change_room', { room_id => $room })->{success}, 'they go in');
    is(join(' ', @{ $route->get($who{bob}, '/api/chatroom/') }{qw(currentRoomId room_name)}), "$room mf room $$", '  and every other tab can tell');
    $route->post($who{bob}, '/api/chatroom/change_room', { room_id => 0 });
};

subtest "a bot's sent messages" => sub {
    my $bots = $APP->getVars($DB->getNode('bot inboxes', 'setting'));
    my ($bot) = grep { $_ } map { $DB->getNode($_, 'user') } sort keys %$bots;
    plan skip_all => 'no bots here' unless $bot;
    my $sent = sub {
        $DB->sqlInsert('message_outbox', { author_user => $_[0]{node_id}, msgtext => 'mf sent', archive => 0 });
        return $DB->sqlSelect('MAX(message_id)', 'message_outbox', "author_user=$_[0]{node_id}");
    };
    my $there = sub { $DB->sqlSelect('COUNT(*)', 'message_outbox', "message_id=$_[0]") };
    my $id = $sent->($bot);
    $route->post($who{alice}, "/api/messages/$id/action/delete_outbox", {});
    ok($there->($id), 'a member leaves it alone');
    $route->post($admin, "/api/messages/$id/action/delete_outbox", {});
    ok(!$there->($id), 'whoever runs its mailbox can delete it');
    $id = $sent->($who{alice});
    $route->post($admin, "/api/messages/$id/action/delete_outbox", {});
    ok($there->($id), "nobody deletes a member's");
    $route->post($who{alice}, "/api/messages/$id/action/delete_outbox", {});
    ok(!$there->($id), '  but the member');
};

subtest 'a hidden writeup' => sub {
    push @made, my $e2node = $DB->insertNode("mf e2node $$", 'e2node', $admin, {});
    push @made, my $writeup = $DB->insertNode("mf e2node $$ (idea)", 'writeup', $who{alice}, { doctext => 'text', parent_e2node => $e2node,
        wrtype_writeuptype => $DB->getNode('idea', 'writeuptype')->{node_id}, notnew => 1 });
    my $shown = sub { (($route->page($_[0], $writeup)->{writeup}) || {})->{notnew} };
    is($shown->($who{alice}), 1, 'its author can tell');
    is($shown->($editor), 1, '  so can an editor, who can change it');
    is($shown->($who{bob}), undef, '  and nobody else is told');
    $DB->sqlUpdate('user', { votesleft => 3 }, "user_id=$who{bob}{node_id}");
    is(($route->page($who{bob}, $writeup)->{user} || {})->{votesleft}, 3, 'the page knows how many votes the viewer has left');
};

subtest 'public categories' => sub {
    my $list = $route->get($editor, '/api/category/list');
    plan skip_all => 'none here' unless @{ $list->{public_categories} || [] };
    ok(!(grep { !$_->{is_public} } @{ $list->{public_categories} }), 'are marked as public');
    ok(!(grep { $_->{is_public} } @{ $list->{your_categories} }, @{ $list->{other_categories} }), '  and others are not');
};

done_testing();
