#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 403_staff_tools_on_members.t
#
# What the staff change about a member (#4953), through the real app: borg counts
# and vars, forbidding, homenode pictures, infections, account locks, moving
# people between rooms, mass messages, node notes and the IP blacklist. Who may,
# who may not, what is refused, and what the database says afterwards. None of it
# moves the member's balances or counts as a visit.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use WriteTest;

my $t = WriteTest->new('tool') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $member = $t->member();
my @below_editor = (guest => undef, member => $member, chanop => $t->chanop);
my @below_admin  = (@below_editor, editor => $t->editor);

my $target  = $t->member(GP => 12, experience => 34, votesleft => 5, vars => { nick => 'keep' });
my $name    = $t->title($target);
my $nobody  = "nobody $$";
my $had     = $t->balances($target);
my $as_admin  = sub { my (@request) = @_; return $t->post($t->root, @request) };
my $as_editor = sub { my (@request) = @_; return $t->post($t->editor, @request) };

subtest 'borg counts and vars' => sub {
    my %with = (
        '/api/borgclinic/setborg'    => { user => $name, count => 4 },
        '/api/oracle/setvar'         => { user => $name, var => 'wuhead', value => 'x' },
        "/api/nodevars/$target/set"  => { key => 'borgnote', value => 'x' },
        "/api/nodevars/$target/bulk" => { set => { borgnote => 'x' } },
        "/api/nodevars/$target/delete" => { key => 'nick' },
    );
    $t->refused(\@below_admin, $_, $with{$_}, { guest => m{nodevars} ? 401 : 200 }) for sort keys %with;
    ok(!$as_admin->('/api/borgclinic/setborg', { user => $name, count => $_ })->{success}, "'$_' isn't a borg count") for 'many', '1.5', '';
    ok(!$as_admin->('/api/borgclinic/setborg', { user => $nobody, count => 1 })->{success}, 'nobody has no borg count');
    ok(!$as_admin->('/api/oracle/setvar', { user => $nobody, var => 'x', value => 1 })->{success}, '... or vars');
    ok(!$as_admin->('/api/oracle/setvar', { user => $name, value => 1 })->{success}, 'a var needs a name');
    ok(!$as_admin->("/api/nodevars/$target/set", { key => 'a b', value => 1 })->{success}, '... without spaces');
    is_deeply($t->vars($target), { nick => 'keep' }, 'nothing was saved');

    is($as_admin->('/api/borgclinic/setborg', { user => $name, count => -2 })->{success}, 1, 'an admin sets a borg count');
    is($as_admin->('/api/oracle/setvar', { user => $name, var => 'wuhead', value => 'c:type' })->{success}, 1, 'the Oracle sets a var');
    is($as_admin->("/api/nodevars/$target/bulk", { set => { one => 1, two => 2, 'a b' => 3 } })->{success}, 1, 'the node vars editor sets several');
    is($as_admin->("/api/nodevars/$target/delete", { key => 'one' })->{success}, 1, '... and removes one');
    ok(!$as_admin->("/api/nodevars/$target/delete", { key => 'one' })->{success}, '... which is then gone');
    is_deeply($t->vars($target), { nick => 'keep', numborged => -2, wuhead => 'c:type', two => 2 }, 'all of it is saved, with what they had');
};

subtest 'forbidding a member' => sub {
    my $lock = sub { return $DB->sqlSelectHashref('nodelock_user, nodelock_reason', 'nodelock', "nodelock_node=$target") };
    $t->at_end(sub { $DB->sqlDelete('nodelock', "nodelock_node=$target") });
    $t->refused(\@below_admin, '/api/nodeforbiddance/forbid', { user => $name, reason => 'no' });
    ok(!$as_admin->('/api/nodeforbiddance/forbid', { user => $nobody })->{success}, 'a name nobody has is refused');
    ok(!$lock->(), 'nobody is forbidden');
    is($as_admin->('/api/nodeforbiddance/forbid', { user => $name, reason => $_ })->{success}, 1, "an admin forbids them: $_") for 'too loud', 'again';
    is_deeply($lock->(), { nodelock_user => $t->root, nodelock_reason => 'too loud' }, '... which is saved once, with who and why');
    $t->refused(\@below_admin, '/api/nodeforbiddance/unforbid', { user_id => $target });
    ok(!$as_admin->('/api/nodeforbiddance/unforbid', { user_id => "$target OR 1=1" })->{success}, 'lifting it takes an id');
    ok($lock->(), 'they are still forbidden');
    is($as_admin->('/api/nodeforbiddance/unforbid', { user_id => $target })->{success}, 1, 'until an admin lifts it');
    ok(!$lock->(), '... for good');
};

subtest 'homenode pictures' => sub {
    my $waiting = sub { return $t->count('newuserimage', "newuserimage_id=$target") };
    my $picture = sub { return $t->field('imgsrc', 'user', "user_id=$target") };
    $DB->sqlInsert('newuserimage', { newuserimage_id => $target });
    $t->at_end(sub { $DB->sqlDelete('newuserimage', "newuserimage_id=$target") });
    $DB->sqlUpdate('user', { imgsrc => '/id-1' }, "user_id=$target");
    $DB->getCache->incrementGlobalVersion($DB->getNodeById($target));

    $t->refused(\@below_editor, "/api/userimages/$_", { userId => $target }) for qw(approve delete);
    ok(!$as_editor->("/api/userimages/$_", { userId => 'x' })->{success}, "$_ takes an id") for qw(approve delete);
    is_deeply([ $waiting->(), $picture->() ], [ 1, '/id-1' ], 'the picture still waits');
    is($as_editor->('/api/userimages/approve', { userId => $target })->{success}, 1, 'an editor approves it');
    is_deeply([ $waiting->(), $picture->() ], [ 0, '/id-1' ], '... so it stays, and waits no more');
    $DB->sqlInsert('newuserimage', { newuserimage_id => $target });
    is($as_editor->('/api/userimages/delete', { userId => $target })->{success}, 1, 'an editor removes it');
    is_deeply([ $waiting->(), $picture->() ], [ 0, '' ], '... so it is gone');
};

subtest 'infections and account locks' => sub {
    $t->set_vars($target, infected => 1);
    $t->refused(\@below_admin, '/api/user/cure', { user_id => $target });
    ok(!$as_admin->('/api/user/cure', { user_id => $member })->{success}, 'only the infected need a cure');
    is($t->vars($target)->{infected}, 1, 'they are still infected');
    is($as_admin->('/api/user/cure', { user_id => $target })->{success}, 1, 'an admin cures them');
    ok(!$t->vars($target)->{infected}, '... which is saved');
    is($t->vars($target)->{nick}, 'keep', '... with their other settings');

    my $locked_by = sub { return $t->field('acctlock', 'user', "user_id=$target") || 0 };
    $DB->sqlInsert('message', { for_user => 0, author_user => $target, msgtext => "spam from $name" });
    $t->refused(\@below_admin, "/api/admin/user/$target/lock", {}, { guest => 401 });
    is($locked_by->(), 0, 'only an admin locks an account');
    my $e2node = $t->node('not a member', 'e2node');
    ok(!$as_admin->("/api/admin/user/$e2node/lock", {})->{success}, '... and only accounts');
    is($as_admin->("/api/admin/user/$target/lock", {})->{success}, 1, 'an admin does');
    is($locked_by->(), $t->root, '... in their name');
    is($t->count('message', "for_user=0 AND author_user=$target"), 0, '... which clears what they said in the chatterbox');
    ok(!$as_admin->("/api/admin/user/$target/lock", {})->{success}, 'not twice');
    ok($t->get($target, '/api/sessions')->{display}{is_guest}, 'someone locked out is a guest');
    $t->refused(\@below_admin, "/api/admin/user/$target/unlock", {}, { guest => 401 });
    is($as_admin->("/api/admin/user/$target/unlock", {})->{success}, 1, 'an admin unlocks it');
    is($locked_by->(), 0, '... which is saved');
    is($t->logged("$name\\'s account was %locked by root"), 2, 'both are logged');
};

subtest 'moving people to another room' => sub {
    my ($a, $b) = map { $t->member() } 1 .. 2;
    my $room = $t->node('room', 'room');
    my $where = sub { return [ map { $t->field('room_id', 'room', "member_user=$_") } $a, $b ] };
    my $move = sub { my ($to, @who) = @_; return $t->post($t->chanop, '/api/bouncer', { room_title => $to, usernames => [ map { $t->title($_) } @who ] }) };
    $DB->sqlInsert('room', { member_user => $_, room_id => 0, nick => $t->title($_) }) for $a, $b;

    $t->refused([ member => $member, editor => $t->editor ], '/api/bouncer', { room_title => $t->title($room), usernames => [ $t->title($a) ] });
    $t->refused([ guest => undef ], '/api/bouncer', {}, { status => 401 });
    ok(!$move->("no such room $$", $a)->{success}, 'the room has to exist');
    ok(!$move->($t->title($room))->{success}, 'and someone has to be named');
    is_deeply($where->(), [ 0, 0 ], 'nobody moved');

    my $r = $t->post($t->chanop, '/api/bouncer', { room_title => $t->title($room), usernames => [ $t->title($a), $nobody ] });
    is($r->{success}, 1, 'a chanop moves someone');
    is_deeply($r->{not_found}, [$nobody], '... and hears about a wrong name');
    is_deeply($where->(), [ $room, 0 ], '... so they are there, and nobody else is');
    is($t->field('in_room', 'user', "user_id=$a"), $room, '... for their next visit too');
    is($move->('outside', $a)->{success}, 1, 'and back outside');
    is_deeply($where->(), [ 0, 0 ], '... where the others are');
};

subtest 'mass messages' => sub {
    my ($a, $b) = map { $t->member() } 1 .. 2;
    $DB->sqlInsert('messageignore', { messageignore_id => $b, ignore_node => $t->editor });
    my @to = map { $t->title($_) } $a, $b;
    my $text = 'massmail ' . $t->stamp;
    $t->at_end(sub { $DB->sqlDelete('message_outbox', 'author_user=' . $t->editor . ' AND msgtext LIKE ' . $DB->quote("%$text%")) });
    $t->refused(\@below_editor, '/api/spamcannon', { recipients => \@to, message => $text });
    ok(!$as_editor->('/api/spamcannon', { recipients => \@to, message => '' })->{success}, 'it needs a message');
    ok(!$as_editor->('/api/spamcannon', { recipients => [], message => $text })->{success}, '... and someone to send it to');
    ok(!$as_editor->('/api/spamcannon', { recipients => [ (@to) x 11 ], message => $text })->{success}, '... but not more than 20');
    is($t->messages($a, "%$text%"), 0, 'nothing was sent');

    my $r = $as_editor->('/api/spamcannon', { recipients => [ @to, $to[0], $nobody ], message => $text });
    is_deeply($r->{sent_to}, [ $to[0] ], 'an editor sends it') or diag(explain($r));
    is(scalar @{ $r->{errors} }, 2, '... and hears who did not get it');
    is($t->messages($a, "(massmail): $text"), 1, '... once to a name given twice');
    is($t->messages($b, "%$text%"), 0, "... and not to someone who ignores them");
    is($t->count('message_outbox', 'author_user=' . $t->editor . ' AND msgtext LIKE ' . $DB->quote("%$text%")), 1, 'their outbox has it once');
};

subtest 'node notes' => sub {
    my $node = $t->node('noted', 'e2node');
    my $other = $t->node('other', 'e2node');
    my $notes = sub { return $t->count('nodenote', "nodenote_nodeid=$node") };
    my $add = { notetext => 'needs a better title' };
    $t->refused(\@below_editor, "/api/nodenotes/$node/create", $add, { status => 401 });
    $as_editor->("/api/nodenotes/$node/create", { notetext => '' });
    is($t->status, 400, 'an empty note is refused');
    is($notes->(), 0, 'nothing was saved');

    my $r = $as_editor->("/api/nodenotes/$node/create", $add);
    is($r->{count}, 1, 'an editor leaves a note');
    is($t->field('noter_user', 'nodenote', "nodenote_nodeid=$node AND notetext='needs a better title'"), $t->editor, '... in their name');
    my $note = $r->{notes}[0]{nodenote_id};
    $t->refused(\@below_editor, "/api/nodenotes/$node/$note/delete", undef, { status => 401, method => 'delete' });
    $t->delete($t->editor, "/api/nodenotes/$other/$note/delete");
    is($t->status, 404, "it isn't a note on another node");
    is($notes->(), 1, 'the note is still there');
    is($t->delete($t->editor, "/api/nodenotes/$node/$note/delete")->{count}, 0, 'an editor deletes it');
    is($notes->(), 0, '... for good');
    is($t->logged('%deleted a node note on "' . $t->title($node) . '"%needs a better title'), 1, '... which is logged');
};

subtest 'the IP blacklist' => sub {
    my $ip = '192.0.2.' . (1 + $$ % 250);    # a documentation address: nobody's
    my $why = 'test ' . $t->stamp;
    my $entry = sub { return $t->field('ipblacklistref_id', 'ipblacklist', "ipblacklist_ipaddress='$ip'") };
    $DB->sqlDelete('ipblacklist', "ipblacklist_ipaddress='$ip'");
    $t->at_end(sub {
        my $ref = $entry->() or return;
        $DB->sqlDelete($_, "ipblacklistref_id=$ref") for qw(ipblacklist ipblacklistref);
    });
    $t->refused(\@below_admin, '/api/ip_blacklist/add', { ips => $ip, reason => $why });
    ok(!$as_admin->('/api/ip_blacklist/add', { ips => $ip, reason => ' ' })->{success}, 'it needs a reason');
    is_deeply([ map { $_->{success} } @{ $as_admin->('/api/ip_blacklist/add', { ips => "300.1.1.1\n$ip.5", reason => $why })->{results} } ], [ 0, 0 ], '... and addresses');
    ok(!$entry->(), 'nothing was blocked');
    is($as_admin->('/api/ip_blacklist/add', { ips => "$ip\n", reason => $why })->{results}[0]{success}, 1, 'an admin blocks an address');
    my $id = $entry->();
    ok($id, '... which is saved');
    is($t->field('ipblacklist_user', 'ipblacklist', "ipblacklist_ipaddress='$ip'"), $t->root, '... in their name');
    $t->refused(\@below_admin, '/api/ip_blacklist/remove', { id => $id });
    ok(!$as_admin->('/api/ip_blacklist/remove', { id => 'all' })->{success}, 'removing one takes its id');
    is($entry->(), $id, 'it is still blocked');
    is($as_admin->('/api/ip_blacklist/remove', { id => $id })->{success}, 1, 'an admin lifts it');
    ok(!$entry->(), '... for good');
};

$t->moved($target, $had, {}, 'none of it moved a balance');
$t->nobody_visited;
done_testing();
