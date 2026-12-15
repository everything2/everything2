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

my $api = Everything::API::chatter->new(DB => $DB, APP => $APP);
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

subtest 'borged and chat-suspended members are told why' => sub {
    $set_vars->(sub { $_[0]{borged} = time; $_[0]{numborged} = 1 });
    my $res = $say->("borged chatter $$");
    is($res->[1]{success}, 0, 'a borged member cannot chat');
    like($res->[1]{error}, qr/borged/, 'and is told they are borged');
    $set_vars->(sub { delete $_[0]{borged}; delete $_[0]{numborged} });

    my $chat = $DB->getNode('chat', 'sustype');
    SKIP: {
        skip 'no chat suspension type', 4 unless $chat;
        $DB->sqlInsert('suspension', { suspension_user => $uid, suspension_sustype => $chat->{node_id} });
        my $cb = $chatterbox->();
        ok(${ $cb->{chatSuspended} }, 'the page data shows the suspension');
        $res = $say->("suspended chatter $$");
        is($res->[1]{success}, 0, 'a suspended member cannot chat');
        like($res->[1]{error}, qr/suspended from public chat/, 'and is told they are suspended');
        $DB->sqlDelete('suspension', "suspension_user=$uid");
        ok(!${ $chatterbox->()->{chatSuspended} }, 'and the flag clears with the suspension');
    }
    is($DB->sqlSelect('COUNT(*)', 'message', "for_user=0 AND author_user=$uid"), 0, 'nothing reached the room');
};

$DB->sqlDelete('message', "author_user=$uid");
$DB->sqlDelete('suspension', "suspension_user=$uid");
TestSeed::cleanup($DB);

done_testing();
