#!/usr/bin/perl -w

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Request;
use Everything::API::chatter;
use TestSeed;

initEverything('development-docker');

# The chatterbox knows when a member has public chatter off, is chat-suspended or is borged,
# and says so when a message isn't posted (#4868). Uses a throwaway member, so no other test's
# chat state changes.

my $member = TestSeed::make_user($DB, $APP, label => 'chat');
ok($member, 'a member to chat as') or BAIL_OUT('could not make a member');
$DB->sqlUpdate('user', { in_room => 0 }, "user_id=$member->{node_id}");
my $uid = $member->{node_id};

# A request whose POST body is the chatter, for the chatter API
{
    package T283::Request;
    sub new { my ($class, %a) = @_; return bless {%a}, $class }
    sub user { return $_[0]{user} }
    sub JSON_POSTDATA { return $_[0]{data} }
    sub is_guest { return 0 }
}

my $api = Everything::API::chatter->new;
my $say = sub {
    my ($text) = @_;
    my $user = $APP->node_by_id($uid);
    return $api->create(T283::Request->new(user => $user, data => { message => $text }));
};
my $vars_of = sub { return Everything::getVars($DB->getNodeById($uid, 'force')) };
my $set_vars = sub {
    my ($change) = @_;
    my $node = $DB->getNodeById($uid, 'force');
    my $v = Everything::getVars($node);
    $change->($v);
    Everything::setVars($node, $v);
};
my $chatterbox = sub {
    my $USER = $DB->getNodeById($uid, 'force');
    my $NODE = $DB->getNode('tomato', 'e2node') || $USER;
    my $req = Everything::Request->new(user => $APP->node_by_id($uid), node => $APP->node_by_id($NODE->{node_id}));
    my $blob = $APP->buildNodeInfoStructure($NODE, $USER, Everything::getVars($USER), $req->cgi, $req);
    return $blob->{chatterbox};
};

subtest 'the page data carries the chat state' => sub {
    my $cb = $chatterbox->();
    ok(!${ $cb->{publicChatterOff} }, 'public chatter on');
    ok(!${ $cb->{chatSuspended} }, 'not suspended');
    is($cb->{easterEggs}, 0, 'no easter eggs');

    $set_vars->(sub { $_[0]{publicchatteroff} = 1; $_[0]{easter_eggs} = 3 });
    $cb = $chatterbox->();
    ok(${ $cb->{publicChatterOff} }, 'public chatter off');
    is($cb->{easterEggs}, 3, 'three easter eggs');
    $set_vars->(sub { delete $_[0]{publicchatteroff}; delete $_[0]{easter_eggs} });
};

subtest '/chatteroff and /chatteron' => sub {
    my $res = $say->('/chatteroff');
    is($res->[0], 200, 'HTTP 200');
    is($res->[1]{success}, 1, '/chatteroff works');
    is($res->[1]{public_chatter_off}, 1, 'and reports chatter is now off');
    ok($vars_of->()->{publicchatteroff}, 'the setting is saved');

    $res = $say->("plain chatter $$");
    is($res->[1]{success}, 0, 'plain chatter is not posted while chatter is off');
    like($res->[1]{error}, qr/Public chatter is off.*\/chatteron/, 'and says why, and how to turn it back on');
    is($DB->sqlSelect('COUNT(*)', 'message', "for_user=0 AND author_user=$uid"), 0, 'nothing reached the room');

    $res = $say->('/chatteron');
    is($res->[1]{success}, 1, '/chatteron works while chatter is off');
    is($res->[1]{public_chatter_off}, 0, 'and reports chatter is back on');
    ok(!$vars_of->()->{publicchatteroff}, 'the setting is cleared');

    $res = $say->("plain chatter again $$");
    is($res->[1]{success}, 1, 'plain chatter posts again');
    $DB->sqlDelete('message', "for_user=0 AND author_user=$uid");
};

# Borged and chat-suspended members can't post to the room but can still send private
# messages from the chatterbox, and a borg ends on time (#4834).
my $friend = TestSeed::make_user($DB, $APP, label => 'pal');
my $fid = $friend->{node_id};
my $msgs_to_friend = sub { return $DB->sqlSelect('COUNT(*)', 'message', "for_user=$fid AND author_user=$uid") };
my $room_lines = sub { return $DB->sqlSelect('COUNT(*)', 'message', "for_user=0 AND author_user=$uid") };
my $kept_out = sub {
    my ($why, $state) = @_;
    my $before = $msgs_to_friend->();
    my $res = $say->("/msg $friend->{title} hello while $state $$");
    is($res->[1]{success}, 1, "a $state member can /msg");
    is($msgs_to_friend->(), $before + 1, 'and the message arrives');
    $res = $say->("/tell $friend->{title} again while $state $$");
    is($res->[1]{success}, 1, "and /tell");
    is($say->('/help')->[1]{success}, 1, 'and /help');

    for my $line ("room chatter while $state $$", "/me waves while $state $$", '/roll 1d6', '/whisper psst') {
        $res = $say->($line);
        is($res->[1]{success}, 0, "but '$line' is not posted");
        like($res->[1]{error}, $why, 'and they are told why');
        like($res->[1]{error}, qr{/msg}, 'and that /msg still works');
    }
    is($room_lines->(), 0, 'nothing reached the room');
};

subtest 'a borged member can /msg but not chat' => sub {
    $set_vars->(sub { $_[0]{borged} = time; $_[0]{numborged} = 1 });
    $kept_out->(qr/borged/, 'borged');
    ok($vars_of->()->{borged}, 'the borg is still running');
    $set_vars->(sub { delete $_[0]{borged}; delete $_[0]{numborged} });
};

subtest 'a borg ends on time, without a page load' => sub {
    # numborged 1 means a 7-minute borg; this one started 8 minutes ago
    $set_vars->(sub { $_[0]{borged} = time - 480; $_[0]{numborged} = 1 });
    my $res = $say->("back from the borg $$");
    is($res->[1]{success}, 1, 'an expired borg does not block chatter');
    is($room_lines->(), 1, 'the line reached the room');
    my $v = $vars_of->();
    ok(!$v->{borged}, 'the borg is cleared');
    ok($v->{lastborg}, 'and remembered as the last borg');
    $DB->sqlDelete('message', "for_user=0 AND author_user=$uid");

    # A legacy borged=1 flag reads as long over
    $set_vars->(sub { $_[0]{borged} = 1 });
    is($say->("legacy flag $$")->[1]{success}, 1, 'a legacy borged flag does not block chatter');
    $DB->sqlDelete('message', "for_user=0 AND author_user=$uid");
    $set_vars->(sub { delete @{ $_[0] }{qw(borged numborged lastborg)} });
};

subtest 'is_borged' => sub {
    my $member = $APP->node_by_name('normaluser1', 'user');
    my $now = time;
    ok(!$member->is_borged({}), 'not borged');
    ok($member->is_borged({ borged => $now, numborged => 1 }), 'just borged');
    ok($member->is_borged({ borged => $now - 400, numborged => 1 }), 'a borg lasts 7 minutes at numborged 1');
    ok(!$member->is_borged({ borged => $now - 430, numborged => 1 }), 'and is over after');
    ok($member->is_borged({ borged => $now - 500, numborged => 2 }), 'a borg lasts 9 minutes at numborged 2');
    ok($member->is_borged({ borged => $now - 400, numborged => ' ' }), 'a stored 0 (" ") counts as 1');
    ok(!$member->is_borged({ borged => 1 }), 'a legacy flag is over');
};

subtest 'a chat-suspended member can /msg but not chat' => sub {
    my $chat = $DB->getNode('chat', 'sustype');
    plan skip_all => 'no chat suspension type' unless $chat;
    $DB->sqlInsert('suspension', { suspension_user => $uid, suspension_sustype => $chat->{node_id} });
    ok(${ $chatterbox->()->{chatSuspended} }, 'the page data shows the suspension');
    $kept_out->(qr/suspended from public chat/, 'suspended');
    $DB->sqlDelete('suspension', "suspension_user=$uid");
    ok(!${ $chatterbox->()->{chatSuspended} }, 'and the flag clears with the suspension');
};

$DB->sqlDelete('message', "author_user=$uid");
$DB->sqlDelete('suspension', "suspension_user=$uid");
TestSeed::cleanup($DB);

done_testing();
