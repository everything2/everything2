#!/usr/bin/perl -w

# What the staff tools and a few member tools say and record is what happened: GP nobody got isn't
# reported, a thank-you names the writeup, and things that aren't there are refused.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use WriteTest;

my $t = WriteTest->new('reports') or plan skip_all => 'app.psgi unavailable';
my ($root, $DB) = ($t->root, $t->DB);

subtest 'GP for a member who has opted out of it' => sub {
    for my $tool (
        [ '/api/websterbless/bless', sub { { blessings => [ { user => $_[0] } ] } }, 3 ],
        [ '/api/teddybear/hug', sub { { usernames => [ $_[0] ] } }, 2 ],
        [ '/api/superbless/fiery_hug', sub { { users => [ { username => $_[0] } ] } }, -1 ],
    ) {
        my ($path, $body, $gp) = @$tool;
        my ($taker, $abstainer) = ($t->member(GP => 10), $t->member(GP => 10, vars => { GPoptout => 1 }));
        for my $case ([ $taker, $gp ], [ $abstainer, 0 ]) {
            my ($id, $change) = @$case;
            my $before = $t->balances($id);
            my $said = $t->post($root, $path, $body->($t->title($id)))->{results}[0];
            ok($said->{success}, "$path: the tool runs") or diag explain $said;
            is($t->balances($id)->{GP} - $before->{GP}, $change, "  and changes $change GP");
            my $amount = abs $change;
            if ($change) { like($said->{message}, qr/\b$amount GP/, '  and says so') }
            else         { like($said->{message}, qr/opted out/, '  and says why not') }
            ok($t->logged('%' . $t->title($id) . "% $amount GP%"), '  the security log has it too');
        }
    }
};

subtest 'the thank-you for a correction names the writeup' => sub {
    my ($named, $not) = map { $t->member } 1 .. 2;
    $t->post($root, '/api/websterbless/bless', { blessings => [
        { user => $t->title($named), writeup => 'Aardvark' }, { user => $t->title($not) } ] });
    is($t->messages($named, 're [Aardvark]: Thank you!%'), 1, 'when one is given');
    is($t->messages($not, 'Thank you!%'), 1, 'and only then');
};

subtest 'homenode pictures' => sub {
    my $member = $t->member;
    my $e2node = $t->node('a topic', 'e2node', $member);
    $t->refused([ editor => $t->editor ], '/api/userimages/delete', { userId => $e2node });
    ok($t->post($t->editor, '/api/userimages/delete', { userId => $member })->{success}, 'an editor removes one');
    is($t->field('seclog_user', 'seclog', "seclog_subject=$member ORDER BY seclog_id DESC LIMIT 1"), $t->editor, '  and the log says who');
};

subtest 'polls need two answers' => sub {
    for my $options ([ '', '  ' ], [ 'one', '' ], 'one, two', { one => 1, two => 2 }) {
        my $r = $t->post($root, '/api/poll_creator/create', { title => $t->stamp . ' poll', question => 'Which?', options => $options });
        ok(!$r->{success}, 'refused') or $t->adopt($r->{poll_id});
        is($r->{error}, 'At least 2 answer options are required', '  and says why');
    }
};

subtest 'blocking someone who does not exist' => sub {
    my $member = $t->member;
    my $nobody = $DB->sqlSelect('MAX(node_id)', 'node') + 100_000;
    ok(!$t->post($member, "/api/userinteractions/$nobody/action/update", { hide_writeups => 1, block_messages => 1 })->{success}, 'is refused');
    is($t->count('messageignore', "messageignore_id=$member"), 0, '  and nothing is saved');
    ok(!$t->vars($member)->{unfavoriteusers}, '  anywhere');
};

subtest 'unlinking from a group what is not there' => sub {
    my $group = $t->node('a group', 'usergroup', $root);
    my $node  = $t->node('not picked', 'e2node', $root);
    $t->refused([ admin => $root ], '/api/usergrouppicks/unlink', { weblog_id => $group, node_id => $node });
    $DB->sqlInsert('weblog', { weblog_id => $group, to_node => $node, linkedby_user => $root });
    $t->at_end(sub { $DB->sqlDelete('weblog', "weblog_id=$group") });
    ok($t->post($root, '/api/usergrouppicks/unlink', { weblog_id => $group, node_id => $node })->{success}, 'what is there is unlinked');
};

subtest 'an order that names a writeup twice' => sub {
    my $e2node = $t->node('two writeups', 'e2node', $root);
    my ($first, $second) = map { $t->writeup($e2node, $t->member) } 1 .. 2;
    my $path = "/api/e2node/$e2node/reorder";
    $t->refused([ admin => $root ], $path, { writeup_ids => [ $first, $first ] });
    ok($t->post($root, $path, { writeup_ids => [ $second, $first ] })->{success}, 'one that names each once is saved');
};

$t->nobody_visited;
done_testing();
