#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 406_a_members_own_settings.t
#
# What members change about their own account (#4953), through the real app:
# preferences, nodelets, notelet, links, weblog menu, theme, node tracker,
# messages, notifications, drafts being written and chatterbox rooms. A guest is
# refused, bad input changes nothing, and a change is saved without losing the
# member's other settings.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use WriteTest;

my $t = WriteTest->new('own') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my @guest = (guest => undef);
my $other = $t->member();

# A setting of the member's that nothing here is about
my $with = sub { my (%vars) = @_; return $t->member(vars => { %vars, nick => 'keep' }) };
my $saved = sub {
    my ($member, $expected, $name) = @_;
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    my $vars = $t->vars($member);
    delete $vars->{ipaddy};    # where they last signed in from
    return is_deeply($vars, { %$expected, nick => 'keep' }, $name);
};

subtest 'preferences and nodelets' => sub {
    my $member = $with->(nohints => 1);
    my $post = sub { my (@request) = @_; return $t->post($member, @request) };
    $t->refused(\@guest, '/api/preferences/set', { nogradlinks => 1 }, { status => 401 });
    ok(!$post->('/api/preferences/set', $_)->{success}, 'refused: ' . (join(' ', %$_) || 'nothing')) for {}, { nogradlinks => 7 }, { cools => 100 }, { nogradlinks => 1, num_newwus => 3 };
    $saved->($member, { nohints => 1 }, 'nothing was saved');
    is($post->('/api/preferences/set', { nogradlinks => 1, nohints => 0, num_newwus => 30 })->{num_newwus}, 30, 'a member sets some');
    $saved->($member, { nogradlinks => 1, num_newwus => 30 }, '... which are saved, and the default ones left out');

    my ($first, $second) = map { $DB->getNode($_, 'nodelet')->{node_id} } 'New Writeups', 'Chatterbox';
    $t->refused(\@guest, '/api/nodelets', { nodelet_ids => [$first] }, { status => 401 });
    ok(!$post->('/api/nodelets', { nodelet_ids => $_ })->{success}, 'nodelets are a list of ids') for 'x', ['x'];
    is($post->('/api/nodelets', { nodelet_ids => [ $second, $other, $first ] })->{success}, 1, 'a member picks their nodelets');
    $saved->($member, { nogradlinks => 1, num_newwus => 30, nodelets => "$second,$first" }, '... in that order, and only nodelets');

    my $notification = $DB->getNode('voting', 'notification')->{node_id};
    $t->refused(\@guest, '/api/preferences/notifications', { notifications => {} }, { status => 401 });
    ok(!$post->('/api/preferences/notifications', { notifications => $_ })->{success}, 'only notifications can be followed') for { $other => 1 }, { x => 1 }, ['x'];
    ok(!$t->vars($member)->{settings}, 'nothing was saved');
    is($post->('/api/preferences/notifications', { notifications => { $notification => 1 } })->{success}, 1, 'a member follows one');
    is($t->vars($member)->{settings}, qq({"notifications":{"$notification":1}}), '... which is saved');

    $t->refused([ @guest ], '/api/preferences/admin', { macros => { room => 'hi' } }, { status => 401 });
    $t->refused([ member => $member, chanop => $t->chanop ], '/api/preferences/admin', { macros => { room => 'hi' } });
};

subtest 'theme, notelet, links and weblog menu' => sub {
    my $member = $with->(customstyle => 'body{}');
    my $post = sub { my (@request) = @_; return $t->post($member, @request) };
    my %vars;
    no warnings 'redefine';    ## no critic (ProhibitNoWarnings)
    local *Everything::Node::user::weblog_ids = sub { return [ 11, 22 ] };
    $t->refused(\@guest, @$_) for [ '/api/customstyle/clear', {} ], [ '/api/notelet/save', { notelet_source => 'x' } ], [ '/api/notelet/castrate', {} ],
        [ '/api/personallinks/add', { title => 'x' }, { status => 401 } ], [ '/api/personallinks/update', { links => ['x'] }, { status => 401 } ],
        [ '/api/personallinks/delete/0', undef, { status => 401, method => 'delete' } ], [ '/api/weblogmenu/update', {}, { status => 401 } ];

    is($post->('/api/customstyle/clear', {})->{success}, 1, 'a member clears their theme');
    $saved->($member, \%vars, '... and nothing else');

    ok(!$post->('/api/personallinks/add', { title => '' })->{links}, 'a link needs a title');
    is_deeply($post->('/api/personallinks/add', { title => 'one [1]' })->{links}, ['one &#91;1&#93;'], 'a member adds a link, safely');
    is_deeply($post->('/api/personallinks/update', { links => [ 'two', ' ', 'three' ] })->{links}, [ 'two', 'three' ], 'then puts others in its place');
    ok(!$post->('/api/personallinks/update', { links => [ (1) x 21 ] })->{links}, 'twenty is the most');
    ok(!$t->delete($member, '/api/personallinks/delete/2')->{links}, "one that isn't there can't be deleted");
    ok(!$t->delete($member, '/api/personallinks/delete/0?title=three')->{links}, 'nor one that is not the link they see there');
    is_deeply($t->delete($member, '/api/personallinks/delete/0?title=two')->{links}, ['three'], 'one that is can');
    $vars{personal_nodelet} = 'three';
    $saved->($member, \%vars, '... all of which is saved');

    is($post->('/api/weblogmenu/update', { nameifyWeblogs => 1, weblogs => { 11 => 0, 22 => 1, 33 => 0 } })->{success}, 1, 'a member hides a weblog');
    @vars{qw(nameifyweblogs hide_weblog_11 hidden_weblog)} = (1, 1, 1);
    $saved->($member, \%vars, '... and only one of theirs');
    $post->('/api/weblogmenu/update', { nameifyWeblogs => 0, weblogs => { 11 => 1, 22 => 1 } });
    delete @vars{qw(nameifyweblogs hide_weblog_11 hidden_weblog)};
    $saved->($member, \%vars, '... and shows it again');

    my $r = $post->('/api/notelet/save', { notelet_source => "<b>mine</b><!-- why -->" });
    is($r->{notelet_raw}, '<b>mine</b><!-- why -->', 'a member writes a notelet');
    is($t->vars($member)->{noteletRaw}, '<b>mine</b><!-- why -->', '... which is saved');
    is($t->vars($member)->{noteletScreened}, '<b>mine</b>', '... and shown without the comment');
    $post->('/api/notelet/castrate', {});
    is_deeply([ @{ $t->vars($member) }{qw(noteletRaw noteletScreened)} ], [ '// <b>mine</b><!-- why -->', '' ], 'castrated, it is kept and not shown');
    ok(!$post->('/api/notelet/save', { notelet_source => 'x' x 501 })->{error}, 'a longer one is fine');
    is(length $t->vars($member)->{noteletRaw}, 501, '... and all saved');
    is(length $t->vars($member)->{noteletScreened}, 500, '... though a new member is shown 500 characters');
    $post->('/api/notelet/save', { notelet_source => '' });
    is($t->vars($member)->{noteletRaw}, undef, 'an empty one is none');
};

subtest 'the node tracker' => sub {
    my $member = $t->member(experience => 77);
    my $rows = sub { return $t->count('nodetracker', "tracker_user=$member") };
    $t->at_end(sub { $DB->sqlDelete('nodetracker', "tracker_user=$member") });
    $t->writeup($t->node('tracked', 'e2node'), $member);
    $t->refused(\@guest, '/api/node_tracker/update', {});
    is($rows->(), 0, 'nothing is tracked yet');
    is($t->post($member, '/api/node_tracker/update', {})->{success}, 1, 'a member updates theirs') for 1, 2;
    is($rows->(), 1, '... which is saved in one place');
    like($t->field('tracker_data', 'nodetracker', "tracker_user=$member"), qr/\A77:1:/, '... with their XP and one writeup');
};

subtest 'messages' => sub {
    my ($to, $blocker) = map { $t->member() } 1 .. 2;
    $DB->sqlInsert('messageignore', { messageignore_id => $blocker, ignore_node => $other });
    my $text = 'hello ' . $t->stamp;
    my $send = sub { my ($as, %o) = @_; return $t->post($as, '/api/messages/create', { for_id => $to, message => $text, %o }) };
    my $sent = sub { return $t->count('message_outbox', "author_user=$other") };
    $t->at_end(sub { $DB->sqlDelete('message_outbox', "author_user=$other") });
    $t->refused(\@guest, '/api/messages/create', { for_id => $to, message => $text }, { status => 401 });
    ok(!$send->($other, %$_)->{success}, 'refused: ' . join ' ', keys %$_) for { message => ' ' }, { message => 'x' x 1001 }, { for_id => $t->node('mute', 'e2node') },
        { for_id => 0, for => "nobody $$" }, { send_as => $t->root }, { for_id => $blocker };
    is($t->count('message', "for_user IN ($to, $blocker)") + $sent->(), 0, 'nothing was sent');
    is($send->($other)->{success}, 1, 'a member writes to another');
    my $id = $t->field('message_id', 'message', "for_user=$to AND author_user=$other");
    ok($id, '... who gets it');
    is($sent->(), 1, '... and the sender has a copy');

    for my $what (qw(archive delete)) {
        $t->refused([ @guest, sender => $other, editor => $t->editor ], "/api/messages/$id/action/$what", {}, { status => 403 });
    }
    my $archived = sub { return $t->field('archive', 'message', "message_id=$id") };
    is($archived->(), 0, 'it is still where it was');
    $t->post($to, "/api/messages/$id/action/$_->[0]", {}), is($archived->(), $_->[1], "$_->[0]d") for [ archive => 1 ], [ unarchive => 0 ];
    $t->post($to, "/api/messages/$id/action/delete", {});
    is($t->count('message', "message_id=$id"), 0, 'and deleted, by the one it is for');
    my $copy = $t->field('message_id', 'message_outbox', "author_user=$other");
    $t->refused([ @guest, recipient => $to ], "/api/messages/$copy/action/delete_outbox", {}, { status => 403 });
    is($sent->(), 1, 'the copy is still there');
    $t->post($other, "/api/messages/$copy/action/delete_outbox", {});
    is($sent->(), 0, '... until its sender deletes it');
};

subtest 'notifications' => sub {
    my $member = $t->member();
    my $notification = $DB->getNode('voting', 'notification')->{node_id};
    $DB->sqlInsert('notified', { user_id => $member, notification_id => $notification, args => '{}', is_seen => 0, -notified_time => 'NOW()' });
    my $id = $t->field('notified_id', 'notified', "user_id=$member");
    my $seen = sub { return $t->field('is_seen', 'notified', "notified_id=$id") };
    $t->at_end(sub { $DB->sqlDelete('notified', "user_id IN ($member, $other)") });
    $t->refused([ @guest, 'other member' => $other, editor => $t->editor ], '/api/notifications/dismiss', { notified_id => $id }, { status => 403, guest => 401 });
    ok(!$t->post($member, '/api/notifications/dismiss', { notified_id => $_ })->{success}, "'$_' is refused") for "$id OR 1=1", 0;
    is($seen->(), 0, 'it is still new');
    ok(!$t->post($member, '/api/notifications/dismiss', { notified_id => $id })->{error}, 'the member it is for dismisses it');
    is($seen->(), 1, '... which is saved');
};

subtest 'a draft being written' => sub {
    my $member = $t->member();
    my $draft = $t->node('draft', 'draft', $member, { doctext => 'one' });
    my $text = sub { return $t->field('doctext', 'document', "document_id=$draft") };
    my $versions = sub { return $t->count('autosave', "node_id=$draft") };
    $t->at_end(sub { $DB->sqlDelete('autosave', "node_id=$draft") });
    my $save = sub { my ($doctext, $id) = @_; return $t->post($member, '/api/autosave', { node_id => $id // $draft, doctext => $doctext }) };
    $t->refused([ 'other member' => $other, editor => $t->editor ], '/api/autosave', { node_id => $draft, doctext => 'mine' }, { status => 403 });
    ok(!$t->post(undef, '/api/autosave', { node_id => $draft, doctext => 'mine' })->{success}, 'nor for a guest');
    ok(!$save->('x', $_)->{success}, "node '$_' is refused") for 0, 999_999_999;
    is_deeply([ $text->(), $versions->() ], [ 'one', 0 ], 'the draft is as it was');
    is($save->('two')->{saved}, 1, 'its author keeps writing');
    is_deeply([ $text->(), $versions->() ], [ 'two', 1 ], '... which is saved, and the version before it kept');
    is($save->('two')->{saved}, 0, 'the same text again is nothing to save');
    my $old = $t->field('autosave_id', 'autosave', "node_id=$draft");
    ok(!$t->post($other, "/api/autosave/$old/restore", {})->{success}, "somebody else can't bring the old one back");
    is($text->(), 'two', '... so it is as it was');
    is($t->post($member, "/api/autosave/$old/restore", {})->{success}, 1, 'its author can');
    is($text->(), 'one', '... which is saved');
};

subtest 'chatterbox rooms' => sub {
    my $member = $with->();
    my $regular = $t->member(experience => 1_000_000, numwriteups => 1000);
    my $room = $t->node('room', 'room');
    my $where = sub { my ($who) = @_; return join ',', $t->field('room_id', 'room', "member_user=$who"), $t->field('in_room', 'user', "user_id=$who") };
    my $go = sub { my ($as, $id) = @_; return $t->post($as, '/api/chatroom/change_room', { room_id => $id }) };
    $t->refused(\@guest, "/api/chatroom/$_", { room_id => $room, cloaked => 1, room_title => 'x' }, { status => 401 }) for qw(change_room set_cloaked create_room lock_room);
    ok(!$go->($member, $other)->{success}, 'only a room can be entered');
    is($go->($member, $room)->{success}, 1, 'a member enters one');
    is($where->($member), "$room,$room", '... which is saved');

    $t->refused([ member => $member, regular => $regular, editor => $t->editor ], '/api/chatroom/lock_room', { room_id => $room, locked => 1 }, { status => 403 });
    is($t->post($t->root, '/api/chatroom/lock_room', { room_id => $room, locked => 1 })->{success}, 1, 'an admin locks it');
    is($t->field('roomlocked', 'roomdata', "roomdata_id=$room"), 1, '... which is saved');
    ok(!$go->($regular, $room)->{success}, '... so another member stays out');
    is($go->($member, 0)->{success}, 1, 'and the first leaves');
    is($where->($member), '0,0', '... for outside');

    my $title = 'own room ' . $t->stamp;
    $t->refused([ 'new member' => $member ], '/api/chatroom/create_room', { room_title => $title }, { status => 403 });
    ok(!$t->post($regular, '/api/chatroom/create_room', { room_title => $_ })->{success}, "a room can't be called '" . substr($_, 0, 10) . "'") for ' ', 'Outside', 'x' x 81, $t->title($room);
    is($t->field('in_room', 'user', "user_id=$regular"), 0, 'nobody moved');
    my $new = $t->adopt($t->post($regular, '/api/chatroom/create_room', { room_title => $title, room_doctext => 'quiet' })->{room_id});
    ok($new, 'a regular makes a room') or return;
    is($t->field('author_user', 'node', "node_id=$new"), $regular, '... which is theirs');
    is($where->($regular), "$new,$new", '... and they are in it');

    $t->refused([ 'new member' => $member ], '/api/chatroom/set_cloaked', { cloaked => 1 }, { status => 403 });
    is($t->post($regular, '/api/chatroom/set_cloaked', { cloaked => 1 })->{success}, 1, 'a regular may cloak');
    is_deeply([ $t->vars($regular)->{visible}, $t->field('visible', 'room', "member_user=$regular") ], [ 1, 1 ], '... which is saved');
    $t->post($regular, '/api/chatroom/set_cloaked', { cloaked => 0 });
    is(($t->vars($regular)->{visible} || 0) + $t->field('visible', 'room', "member_user=$regular"), 0, '... and uncloak');
    $saved->($member, {}, "none of it changed the new member's settings");
};

subtest 'achievements' => sub {
    my $member = $t->member();
    $DB->sqlUpdate('user', { karma => 20 }, "user_id=$member");
    my $kept = $DB->getNode('karma20', 'achievement')->{node_id};
    my $earned = sub { return $t->count('achieved', "achieved_user=$member") };
    $t->at_end(sub { $DB->sqlDelete('achieved', "achieved_user=$member") });
    ok(!$t->post(undef, '/api/achievements/check', {})->{success}, 'a guest has none to check');
    is($earned->(), 0, 'none until they look');
    is_deeply($t->post($member, '/api/achievements/check', {})->{awarded}, [$kept], 'a member with the karma for one gets it');
    is($t->count('achieved', "achieved_user=$member AND achieved_achievement=$kept"), 1, '... which is saved');
    is_deeply($t->post($member, '/api/achievements/check', {})->{awarded}, [], '... once');
    is($earned->(), 1, '... and nothing else');
};

# What these do for those who may would change everybody's rooms or a shared account
subtest 'not for members' => sub {
    my $member = $t->member();
    my @who = (guest => undef, member => $member);
    my $rooms = $t->node('busy room', 'room');
    $DB->sqlInsert('room', { room_id => $rooms, member_user => $member, nick => 'x' });
    $t->refused([ @who, editor => $t->editor ], '/api/systemutilities/roompurge', {}, { status => 403 });
    is($t->count('room', "room_id=$rooms"), 1, 'the rooms are not emptied');
    $t->refused(\@who, "/api/markdiscussionsread/$_", {}) for qw(ce admin);
    $t->refused([ editor => $t->editor ], '/api/markdiscussionsread/admin', {});
    is($t->count('lastreaddebate', "user_id=$member"), 0, 'no discussion is marked as read');
    $t->set_vars($member, borged => 1);
    $t->refused([ @who, editor => $t->editor ], '/api/nate_s_secret_unborg_doc/unborg', {});
    is($t->vars($member)->{borged}, 1, 'a borged member stays borged');
};

done_testing();
