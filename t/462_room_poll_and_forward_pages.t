#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 462_room_poll_and_forward_pages.t
#
# Pages that do something for the reader: a chat room's page takes them into the room,
# a poll's shows how they voted, and a node forward sends them somewhere else.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use URI;
use URI::Escape qw(uri_escape);
use Everything;
use Everything::Links;
use PageTest;

my $t = PageTest->new('visit') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $GONE = 2_000_000_001;    # no such node

my $author = $t->someone(author => $t->member());
my $member = $t->id_of('member');

# ---- Rooms ------------------------------------------------------------------
# Only throwaway members open these: opening a room's page moves the reader into it.

subtest 'a room' => sub {
    my $room   = $t->node('room',        'room', undef, { doctext => 'A [quiet] corner', roomlocked => 0, lastused_date => '2001-02-03' });
    my $locked = $t->node('locked room', 'room', undef, { roomlocked => 1, lastused_date => '2001-02-03' });
    $t->at_end(sub { $DB->sqlDelete('room', "room_id IN ($room, $locked)") });
    my $in_room   = sub { return $t->field('in_room', 'user', "user_id=$member") };
    my $last_used = sub { return $t->field('lastused_date', 'roomdata', "roomdata_id=$_[0]") };

    my %shown = ('room.node_id' => $room, 'room.title' => $t->title($room), 'room.doctext' => 'A [quiet] corner', 'room.roomlocked' => 0);
    $t->sends(guest => $room, 'display', { %shown, entered => 0, is_admin => 0 }, 'a guest can read about it but not go in');
    is($last_used->($room), '2001-02-03', 'which is no use of the room');

    $t->sends(member => $room, 'display', { %shown, entered => 1, is_admin => 0 }, 'a member walks in');
    is($in_room->(), $room, 'they are in it now');
    is($t->count('room', "room_id=$room AND member_user=$member"), 1, 'and listed there');
    isnt($last_used->($room), '2001-02-03', 'it counts as used today');

    $t->sends(member => $locked, 'display', { 'room.roomlocked' => 1, 'room.doctext' => '', entered => 0 }, 'a locked one keeps them out');
    is($in_room->(), $room, 'they stay where they were');
    is($last_used->($locked), '2001-02-03', 'and that is no use of it either');

    my $other = $t->node('other room', 'room', undef, { roomlocked => 0, lastused_date => '2001-02-03' });
    $t->at_end(sub { $DB->sqlDelete('room', "room_id=$other") });
    $t->at_end(sub { $DB->sqlDelete('suspension', "suspension_user=$member") });
    $DB->sqlInsert('suspension', { suspension_user => $member, suspendedby_user => $t->id_of('admin'), suspension_sustype => $DB->getNode('changeroom', 'sustype')->{node_id} });
    $t->sends(member => $other, 'display', { entered => 0 }, "someone who may not change rooms isn't told they walked in");
    is($in_room->(), $room, 'they stay where they were');
    is($last_used->($other), '2001-02-03', 'and that is no use of it');
    $t->sends(member => $room, 'display', { entered => 1 }, 'they are still in the room they were in');

    my $outside = $DB->getNode('go outside', 'superdocnolinks');
    $t->sends(member => $room, 'display', { go_outside_id => $outside->{node_id} }, 'there is a way out') if $outside;
    isnt($t->data($_ => $room, 'edit')->{type}, 'basicedit', "a $_ doesn't get its raw fields") for qw(guest member);
    is($t->data(admin => $room, 'edit')->{type}, 'basicedit', 'an admin does');
};

# ---- Polls ------------------------------------------------------------------

subtest 'a poll' => sub {
    my %poll = (question => 'Which one?', doctext => "This\nThat \n  The other", poll_author => $author, e2poll_results => '3,1', totalvotes => 4);
    my %id = map { $_ => $t->node("$_ poll", 'e2poll', $author, { %poll, poll_status => $_ }) } qw(new open closed);
    $t->at_end(sub { $DB->sqlDelete('pollvote', "pollvote_id=$_") for values %id });

    for my $status (sort keys %id) {
        is($t->who_gets($id{$status}, 'display', 'e2poll'), 'guest member author editor admin', "$status: everyone can read it");
        is($t->who_gets($id{$status}, 'edit', 'basicedit'), 'admin', "$status: admins get its raw fields");
    }
    my %shown = ('poll.poll_id' => $id{open}, 'poll.title' => $t->title($id{open}), 'poll.question' => 'Which one?', 'poll.options' => [ 'This', 'That', 'The other' ],
        'poll.results' => [ 3, 1, 0 ], 'poll.totalvotes' => 4, 'poll.poll_status' => 'open', 'poll.poll_author' => { node_id => $author, title => $t->title($author) });
    $t->sends($_ => $id{open}, 'display', { %shown, 'poll.user_vote' => undef }, "$_: the question, a count for each answer, no vote of theirs") for qw(guest member);

    # The first answer is number 0, which is still a vote
    for my $vote ([ member => 0 ], [ author => 2 ]) {
        my ($name, $choice) = @$vote;
        $DB->sqlInsert('pollvote', { pollvote_id => $id{open}, voter_user => $t->id_of($name), choice => $choice });
        $t->sends($name => $id{open}, 'display', { 'poll.user_vote' => $choice }, "$name: how they voted (answer $choice)");
    }
    $t->sends(guest => $id{open}, 'display', { 'poll.user_vote' => undef }, "a guest isn't told how anyone voted");

    my %may_edit = (new => { admin => 1 }, open => {}, closed => {});    # the raw fields are for admins
    for my $status (sort keys %may_edit) {
        $t->sends($_ => $id{$status}, 'display', { 'poll.can_edit' => $may_edit{$status}{$_} || 0 }, "$status, $_: " . ($may_edit{$status}{$_} ? 'an edit link' : 'no edit link'))
            for qw(guest member author editor admin);
    }

    my $bare = $t->node('bare poll', 'e2poll', $author, { poll_author => $GONE, poll_status => 'open' });
    $t->sends(member => $bare, 'display', { 'poll.question' => $t->title($bare), 'poll.options' => [], 'poll.results' => [], 'poll.totalvotes' => 0, 'poll.poll_author.title' => 'Unknown' },
        'one with no question, answers or author we know');
};

# ---- Node forwards ----------------------------------------------------------

# Where someone who opens the forward is sent: the path, and the parameters
sub sent_to {
    my ($name, $id, $params) = @_;
    my $to = URI->new($t->data($name, $id, 'display', $params)->{redirect} // '');
    return ($to->path, { $to->query_form });
}

subtest 'a node forward' => sub {
    my $target = $t->node('the real place', 'e2node', $author);
    my $forward = $t->node('salt & pepper', 'node_forward', undef, { doctext => $target });
    my $title = $t->title($forward);
    my $address = $t->APP->node_by_id($target)->path;

    for my $name (qw(guest member author editor admin)) {
        my ($path, $with) = sent_to($name, $forward);
        is($path, $address, "$name: sent to its target");
        is_deeply($with, { originalTitle => $title }, 'which is told where they came from');
        $t->page_data($name, $forward);
        is($t->status, 303, 'by the page itself too');
    }
    my (undef, $with) = sent_to(guest => $forward, 'lastnode_id=124&originalTitle=First');
    is_deeply($with, { originalTitle => 'First', lastnode_id => 124 }, 'a second forward keeps the first name asked for, and the page they came from');
    is($t->data(admin => $forward, 'edit')->{type}, 'basicedit', 'an admin can still change it');
};

subtest 'a node forward that leads nowhere' => sub {
    my %broken = map { $_->[0] => $t->node("forward: $_->[0]", 'node_forward', undef, $_->[1]) }
        [ 'its target is gone' => { doctext => $GONE } ], [ 'it never had one' => {} ], [ 'its target is a name' => { doctext => 'no such place' } ],
        [ 'it leads back to itself' => {} ];
    my $loop = $broken{'it leads back to itself'};
    $DB->sqlUpdate('document', { doctext => $loop }, "document_id=$loop");
    $t->fresh($loop);

    for my $why (sort keys %broken) {
        my $id = $broken{$why};
        # What a forward adds when it sends you on, which is how it knows it has been here before
        my $params = $id == $loop ? 'originalTitle=' . uri_escape($t->title($id)) : '';
        for my $name (qw(guest member editor)) {
            my ($path, $with) = sent_to($name, $id, $params);
            is($t->page_at($name, "$path?match_all=$with->{match_all}")->{type}, 'findings', "$why: a $name gets a search");
        }
        my ($path, $with) = sent_to(admin => $id, $params);
        is($t->page_at(admin => "$path?displaytype=$with->{displaytype}")->{node_id}, $id, "$why: an admin gets its raw fields, to put it right");
    }
};

$t->nobody_visited;
done_testing();
