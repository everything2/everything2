#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Opening a page only reads (#5220): what one used to save as it was opened is asked of the API by the page
# once it's on screen, or is kept right where it changes.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use PageTest;

initEverything 'everything';

my $t  = PageTest->new('reads') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;

my $member = $t->id_of('member');
my $author = $t->someone(author => $t->member());
my $group  = $t->node('group', 'usergroup');
$DB->insertIntoNodegroup($t->fresh($group), -1, [ $author, $member ]);

# The tables written to while $code runs, once each
sub written {
    my ($code) = @_;
    my %tables;
    my $note = sub {
        my (undef, $sql) = @_;
        $tables{ lc $1 }++ if $sql =~ /\A\s*(?:INSERT\s+(?:IGNORE\s+)?INTO|REPLACE\s+INTO|UPDATE|DELETE\s+FROM)\s+`?(\w+)/i;
        return;
    };
    local $DB->{dbh}{Callbacks} = { do => $note, prepare => $note, prepare_cached => $note };
    $code->();
    return join ' ', sort keys %tables;
}

subtest 'opening a page saves nothing about it' => sub {
    is(written(sub { $DB->sqlUpdate('room', { nick => 'x' }, 'room_id=-1') }), 'room', 'a write is noticed');

    my %page = map { $_->[0] => $t->node(@$_) } (
        [ 'room',          'room' ],
        [ 'discussion',    'debate', $author, { restricted => $group, doctext => 'What next?' } ],
        [ 'collaboration', 'collaboration', $author, { doctext => 'Our text', lockedby_user => $author, locktime => '2001-01-01 00:00:00' } ],
        [ 'document',      'document' ],
        [ 'category',      'category', $author ],
        [ 'registry',      'registry', $author ],
        [ 'poll',          'e2poll', $author, { question => 'Which?', doctext => "This\nThat", poll_author => $author, e2poll_results => '0,0', poll_status => 'open' } ],
        [ 'e2node',        'e2node' ],
    );
    $page{writeup} = $t->writeup($page{e2node}, $author);
    $page{homenode} = $author;
    $page{usergroup} = $group;
    $DB->insertIntoNodegroup($t->fresh($page{collaboration}), -1, [$member]);

    # What every page saves is that the member is here (the room table lists who is), and where they've been
    $t->data(member => $page{document});
    my %view = (discussion => [qw(display compact replyto)], collaboration => [qw(display useredit)]);
    for my $name (sort keys %page) {
        for my $view (@{ $view{$name} || ['display'] }) {
            my $data;
            my $tables = written(sub { $data = $t->data(member => $page{$name}, $view) });
            ok($data->{type}, "$name, $view: has a page");
            is(join(' ', grep { !/\A(?:user|setting|version|node|room)\z/ } split / /, $tables), '', '  and it saves nothing') or diag $tables;
        }
        is(written(sub { $t->data(guest => $page{$name}) }), '', "$name: nothing at all for a guest");
    }
};

subtest 'walking into a room' => sub {
    my $room = $t->node('lounge', 'room', undef, { lastused_date => '2001-02-03' });
    my $in_room = sub { return $t->field('in_room', 'user', "user_id=$member") };
    $t->sends(member => $room, 'display', { can_enter => 1 }, 'the page says they may');
    isnt($in_room->(), $room, "which doesn't take them there");
    is($t->field('lastused_date', 'roomdata', "roomdata_id=$room"), '2001-02-03', 'and is no use of it');

    my $r = $t->post($member, '/api/chatroom/change_room', { room_id => $room });
    ok($r->{success}, 'asking to go in does');
    is($r->{room_name}, $t->title($room), '  and says where that is');
    is($in_room->(), $room, '  they are in it');
    isnt($t->field('lastused_date', 'roomdata', "roomdata_id=$room"), '2001-02-03', '  and it was used today');

    $DB->sqlInsert('suspension', { suspension_user => $member, suspendedby_user => $t->id_of('admin'), suspension_sustype => $DB->getNode('changeroom', 'sustype')->{node_id} });
    $t->at_end(sub { $DB->sqlDelete('suspension', "suspension_user=$member") });
    my $other = $t->node('bar', 'room', undef, { lastused_date => '2001-02-03' });
    ok(!$t->post($member, '/api/chatroom/change_room', { room_id => $other })->{success}, 'someone who may not change rooms stays');
    is($t->field('lastused_date', 'roomdata', "roomdata_id=$other"), '2001-02-03', '  which is no use of the other one');
    ok($t->post($member, '/api/chatroom/change_room', { room_id => $room })->{success}, 'they are still in the one they were in');
    $DB->sqlDelete('suspension', "suspension_user=$member");
    $t->post($member, '/api/chatroom/change_room', { room_id => 0 });
    $t->at_end(sub { $DB->sqlDelete('room', "member_user=$member") });
};

subtest 'editing a collaboration' => sub {
    my $long_ago = '2001-01-01 00:00:00';
    my $id = $t->node('plan', 'collaboration', $author, { doctext => 'First draft', public => 1 });
    $DB->insertIntoNodegroup($t->fresh($id), -1, [ $author, $member ]);
    my $holder = sub { return $t->field('lockedby_user', 'collaboration', "collaboration_id=$id") };
    my $lock = sub { return $t->post($_[0], "/api/collaborations/$id/action/lock") };

    $t->sends(author => $id, 'useredit', { type => 'collaborationEdit', 'collaboration.doctext' => '(not sent)' }, 'the form waits for the lock to show the text');
    ok(!$holder->(), 'opening it takes no lock');
    is_deeply($lock->($author), { success => 1, doctext => 'First draft', public => 1 }, 'asking for one brings the text');
    is($holder->(), $author, '  and it is theirs');

    is_deeply($lock->($member), { success => 0, error => 'Locked by ' . $t->title($author) }, 'someone else is told who has it');
    $t->sends(member => $id, 'useredit', { type => 'collaboration', is_locked => 1, is_locked_by_me => 0, can_edit => 0, 'lockedby.node_id' => $author }, '  and gets the page, not the form');
    ok(!$t->post($member, "/api/collaborations/$id/action/save", { doctext => 'Mine' })->{success}, "  and can't save");
    ok($lock->($t->id_of('editor'))->{success}, 'an editor can take it over');
    $lock->($author);

    $DB->sqlUpdate('collaboration', { lockedby_user => $author, locktime => $long_ago }, "collaboration_id=$id");
    $DB->getCache->incrementGlobalVersion($t->fresh($id));
    $t->sends(member => $id, 'display', { is_locked => 0, lockedby => undef, can_edit => 1 }, 'one that has run out is no lock');
    is($holder->(), $author, "  though the page doesn't clear it");
    ok($lock->($member)->{success}, 'so someone else can have it');
    is($holder->(), $member, '  and does');

    my $outsider = $t->member();
    is_deeply($lock->($outsider), { success => 0, error => 'Permission denied' }, 'only for those who work on it');
    ok(!$lock->(undef)->{success}, 'and not a guest');
    is($holder->(), $member, 'it is still whose it was');
};

subtest 'reading a discussion' => sub {
    my $top = $t->node('topic', 'debate', $author, { restricted => $group, doctext => 'What next?' });
    my $reply = $t->node('answer', 'debatecomment', $author, { root_debatecomment => $top, parent_debatecomment => $top, restricted => $group });
    $t->at_end(sub { $DB->sqlDelete('lastreaddebate', "debateroot_id=$top") });
    my $read = sub { return $t->field('dateread', 'lastreaddebate', "user_id=$_[0] AND debateroot_id=$top") };
    my $mark = sub { return $t->post($_[0], "/api/debatecomments/$_[1]/action/read") };

    ok($mark->($member, $top)->{success}, 'it can be marked as read');
    ok($read->($member), '  and is');
    $DB->sqlUpdate('lastreaddebate', { dateread => '2020-01-01 00:00:00' }, "debateroot_id=$top");
    ok($mark->($member, $reply)->{success}, 'a reply marks the discussion it is in');
    isnt($read->($member), '2020-01-01 00:00:00', '  as read again');
    is($t->count('lastreaddebate', "debateroot_id=$top"), 1, '  with one mark for each reader');

    my $outsider = $t->member();
    is_deeply($mark->($outsider, $top), { success => 0, error => 'Discussion not found' }, 'not by someone outside the group');
    ok(!$mark->(undef, $top)->{success}, 'nor a guest');
    ok(!$mark->($member, $author)->{success}, 'nor anything else than a discussion');
    is($t->count('lastreaddebate', "debateroot_id=$top"), 1, 'which leaves no marks');
};

subtest 'how many writeups they have' => sub {
    my $writer = $t->member();
    my $other  = $t->member();
    my $saved = sub { my $id = $_[0] // $writer; return join '/', $t->vars($id)->{numwriteups} || 0, $t->field('numwriteups', 'user', "user_id=$id") };
    my $editor = $t->APP->node_by_id($t->id_of('editor'));
    my $publish = sub {
        my ($title, $e2node) = @_;
        my $draft = $t->node($title, 'draft', $writer, { doctext => "About $title", publication_status => $DB->getNode('private', 'publication_status')->{node_id} });
        my $r = $t->APP->node_by_id($draft)->publish($t->APP->node_by_id($writer), $t->APP->node_by_id($e2node), $t->APP->node_by_name('idea', 'writeuptype'));
        return $r->{writeup};
    };

    my $tea   = $publish->('tea', my $tea_node = $t->node('tea', 'e2node'));
    is($saved->(), '1/1', 'publishing one counts');
    my $toast = $publish->('toast', $t->node('toast', 'e2node'));
    is($saved->(), '2/2', 'and another');

    $t->APP->node_by_id($toast->node_id)->remove($editor, 'test');
    is($saved->(), '1/1', 'one that is removed no longer does');
    $t->APP->node_by_id($toast->node_id)->republish($editor, $t->APP->node_by_name($t->stamp . ' toast', 'e2node'), $t->APP->node_by_name('idea', 'writeuptype'));
    is($saved->(), '2/2', 'until it is put back');
    $t->APP->node_by_id($toast->node_id)->unpublish($editor, 'test');
    is($saved->(), '1/1', 'or taken down');

    my $r = $t->post($t->id_of('editor'), '/api/renunciation/transfer', { user_from => $t->title($writer), user_to => $t->title($other), namelist => $t->title($tea_node) });
    is(scalar @{ $r->{reparented} || [] }, 1, 'given to someone else') or diag explain $r;
    is($saved->(), '0/0', '  it is not theirs');
    is($saved->($other), '1/1', "  but the other's");

    $t->set_vars($other, numwriteups => ' ');
    $DB->sqlUpdate('user', { numwriteups => 7 }, "user_id=$other");
    $DB->getCache->incrementGlobalVersion($t->fresh($other));
    is($t->APP->node_by_id($other)->recount_writeups, 1, 'it can be counted again');
    is($saved->($other), '1/1', '  whatever was saved');
    is(written(sub { $t->APP->node_by_id($other)->recount_writeups }), '', '  and saves nothing when it was right');
};

subtest 'where they can post to' => sub {
    my $names = $DB->getNode('webloggables', 'setting');
    my ($direct, $outer, $elsewhere) = map { $t->node($_, 'usergroup') } qw(direct outer elsewhere);
    my $inner = $t->node('inner', 'usergroup');
    my $poster = $t->member();
    $DB->insertIntoNodegroup($t->fresh($direct), -1, [$poster]);
    $DB->insertIntoNodegroup($t->fresh($inner),  -1, [$poster]);
    $DB->insertIntoNodegroup($t->fresh($outer),  -1, [$inner]);
    my $before = Everything::Settings->of($names);
    Everything::Settings->save($names, { %$before, map { $_ => 'Testify' } $direct, $outer, $elsewhere });
    $t->at_end(sub {
        my $now = Everything::Settings->of($DB->getNode('webloggables', 'setting'));
        delete @$now{ $direct, $outer, $elsewhere };
        Everything::Settings->save($DB->getNode('webloggables', 'setting'), $now);
    });

    my $ids = sub { return $t->APP->node_by_id($_[0])->weblog_ids };
    is_deeply($ids->($poster), [ sort { $a <=> $b } $direct, $outer ], 'the ones they are in, themselves or through another group');
    is_deeply($ids->($t->member()), [], 'none for somebody in none');
    ok((grep { $_ == $elsewhere } @{ $ids->($t->id_of('admin')) }), 'all of them for an admin');
    is_deeply([ map { $_->{node_id} } @{ $t->get($poster, '/api/weblog/available')->{groups} } ], $ids->($poster), 'which is what they are offered');

    $DB->removeFromNodegroup($t->fresh($direct), $t->fresh($poster), -1);
    is_deeply($ids->($poster), [$outer], 'one they have left is gone at once');
};

done_testing();
