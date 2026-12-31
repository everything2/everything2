#!/usr/bin/perl -w
# A save writes what its request changed, and leaves alone what another request changed meanwhile

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Settings;
use WriteTest;

my $t = WriteTest->new('overlap') or plan skip_all => 'app.psgi unavailable';
my $S = 'Everything::Settings';

# A request's own copy of a member and their settings
my $id   = $t->member;
my $read = sub { my $row = { %{ $t->fresh($id) } }; return ($row, $S->of($row)) };

subtest 'settings' => sub {
    $t->set_vars($id, kept => 'k', off => 0, dropped => 'd', mine => 1, theirs => 't');
    my ($one,   $ones)   = $read->();
    my ($other, $others) = $read->();

    @$others{qw(added off new_to_both)} = ('a', 1, 1);
    delete $others->{theirs};
    $S->save($other, $others);

    @$ones{qw(mine new_to_both)} = (2, '');
    delete $ones->{dropped};
    $S->save($one, $ones);

    my $now = $t->vars($id);
    is($now->{mine}, 2, 'what this one changed is saved');
    ok(!exists $now->{dropped}, '... what it removed is gone');
    is($now->{kept}, 'k', '... and the rest is as it was');
    is($now->{added}, 'a', 'what the other added stays');
    is($now->{off}, 1, '... what it turned on stays on');
    is($now->{new_to_both}, 1, "... also when this one's was off, and new");
    ok(!exists $now->{theirs}, "... and what it removed doesn't come back");
};

subtest 'the rest of the member' => sub {
    my ($one, $ones) = $read->();
    my $title = $t->title($id);
    $t->DB->sqlUpdate('user', { karma => 77 }, "user_id=$id");
    $t->DB->sqlUpdate('document', { doctext => 'A newer bio' }, "document_id=$id");
    $t->DB->sqlUpdate('node', { hits => 1234 }, "node_id=$id");
    $S->save($one, { %$ones, mine => 3 });
    is($t->vars($id)->{mine}, 3, 'the settings are saved');
    is($t->field('karma', 'user', "user_id=$id"), 77, 'and nothing else is, from a copy read earlier');
    is($t->field('doctext', 'document', "document_id=$id"), 'A newer bio', '... in any table');
    is($t->field('hits', 'node', "node_id=$id"), 1234, '... of theirs');
    is($t->title($id), $title);
};

subtest 'your own homenode counts your writeups' => sub {
    $t->writeup($t->node("counted $_", 'e2node'), $id) for 1, 2;
    $t->set_vars($id, numwriteups => 40, nwriteupsupdate => 1000);
    $t->route->page($t->fresh($id), $id);
    my $now = $t->vars($id);
    is($now->{numwriteups}, 2, 'and keeps the number');
    cmp_ok($now->{nwriteupsupdate}, '>', time - 100, '... and when it was counted');
};

subtest 'a message to a group whose members have theirs forwarded' => sub {
    my ($reader, @away) = map { $t->member } 0 .. 12;
    my $forward = sub { my ($from, $to) = @_; $t->DB->sqlUpdate('user', { message_forward_to => $to }, "user_id=$from"); $t->fresh($from) };
    $forward->($_, $reader) for @away;
    my $group = $t->node('away', 'usergroup');
    $t->DB->insertIntoNodegroup($t->fresh($group), -1, [ map { $t->fresh($_) } @away ]);
    my $send = sub {
        my ($to, $text) = @_;
        $t->fresh($to);
        return $t->APP->node_by_id($to)->deliver_message({ from => $t->APP->node_by_id($t->root), message => $text });
    };

    $send->($group, 'first');
    is($t->messages($reader, 'first'), 12, 'gets to all twelve, where they have it sent');

    $forward->($away[0], $away[1]);
    $send->($group, 'second');
    is($t->messages($reader, 'second'), 12, '... also when it takes one of them to another');

    $forward->($away[1], $away[0]);
    ok($send->($away[0], 'third')->{errors}, "and it doesn't go round in a circle");
    $send->($group, 'fourth');
    is($t->messages($reader, 'fourth'), 10, '... which keeps it from nobody else');

    $forward->($away[2], $group);
    $send->($group, 'fifth');
    is($t->messages($reader, 'fifth'), 9, '... nor does one whose goes to the group itself');

    my $inner = $t->node('inner', 'usergroup');
    $t->DB->insertIntoNodegroup($t->fresh($inner), -1, [ $t->fresh($group), $t->fresh($away[3]) ]);
    $t->DB->insertIntoNodegroup($t->fresh($group), -1, $t->fresh($inner));
    $t->fresh($inner);
    $send->($group, 'sixth');
    is($t->messages($reader, 'sixth'), 10, 'a group in a group gets it too, once');
};

subtest 'nothing where a row was asked for' => sub {
    my $poll = $t->node('poll', 'e2poll', $t->root);
    my $r = $t->post($t->root, '/api/poll/delete_vote', { poll_id => $poll, voter_user => $id });
    is($r->{deleted_count}, 0, "a vote that isn't there isn't counted as deleted") or diag explain $r;
};

done_testing;
