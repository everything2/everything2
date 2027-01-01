#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 404_writeups_and_e2nodes.t
#
# The staff's tools for e2nodes and writeups (#4953), through the real app:
# repairing, putting in order, locking, unlinking, hiding from New Writeups and
# giving writeups to someone else. t/318 has retitling, firmlinks and moving a
# writeup to another e2node.
#
# Also what deleting does: an e2node's writeups go back to their authors' drafts,
# and a writeup is taken out of everything that listed it.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use WriteTest;
use Everything::SecurityLog qw(SECLOG_WRITEUP_REORDER);

my $t = WriteTest->new('wu') or plan skip_all => 'app.psgi unavailable';
my ($DB, $APP) = ($t->DB, $t->APP);
my $author = $t->member(GP => 5, experience => 500, vars => { numwriteups => 8 });
my $had    = $t->balances($author);
my $member = $t->member();
my @below_editor = (guest => undef, member => $member, author => $author, chanop => $t->chanop);
my $as_editor = sub { my (@request) = @_; return $t->post($t->editor, @request) };

my $id_of = sub { my ($title, $type) = @_; return $DB->getNode($title, $type)->{node_id} };
my $order = sub { my ($e2node) = @_; return $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id = ? ORDER BY orderby', undef, $e2node) };
my $lock  = sub { my ($e2node) = @_; return $t->field('orderlock_user', 'e2node', "e2node_id=$e2node") || 0 };

subtest 'the order of writeups' => sub {
    my $e2node = $t->node('order', 'e2node');
    # In the group newest first: not the order they belong in
    my ($new, $lede, $old) = map { $t->writeup($e2node, $author, %$_) } { publishtime => '2020-03-03 00:00:00' },
        { publishtime => '2020-02-02 00:00:00', wrtype_writeuptype => $id_of->('lede', 'writeuptype') }, { publishtime => '2020-01-01 00:00:00' };
    my $stranger = $t->writeup($t->node('elsewhere', 'e2node'), $author);
    my $reorder = "/api/e2node/$e2node/reorder";

    $t->refused(\@below_editor, "/api/e2node/$e2node/$_->[0]", $_->[1], { status => 401 }) for [ reorder => { writeup_ids => [ $old, $new, $lede ] } ], [ repair => {} ], [ orderlock => {} ];
    ok(!$as_editor->($reorder, { writeup_ids => $_->[1] })->{success}, "$_->[0] is refused") for
        [ 'no list', undef ], [ 'an empty one', [] ], [ 'one with some left out', [ $old, $new ] ], [ 'one with a writeup from elsewhere', [ $old, $new, $stranger ] ];
    is_deeply($order->($e2node), [ $new, $lede, $old ], 'the order is as it was');

    is($as_editor->($reorder, { writeup_ids => [ $old, $new, $lede ], lock_order => 1 })->{success}, 1, 'an editor puts them in order');
    is_deeply($order->($e2node), [ $old, $new, $lede ], '... which is saved');
    is($lock->($e2node), $t->editor, '... and locks it');
    is($as_editor->("/api/e2node/$e2node/repair", {})->{success}, 1, 'a repair');
    is_deeply($order->($e2node), [ $old, $new, $lede ], '... leaves a locked order alone');
    is($as_editor->($reorder, { lock_order => 0 })->{success}, 1, 'unlocked,');
    is($lock->($e2node), 0, '... which is saved,');
    is($as_editor->("/api/e2node/$e2node/repair", {})->{success}, 1, 'a repair');
    is_deeply($order->($e2node), [ $lede, $old, $new ], '... puts the lede first and then the oldest');
    is($as_editor->($reorder, { reset_to_default => 1 })->{success}, 1, 'resetting');
    is_deeply($order->($e2node), [ $lede, $old, $new ], '... comes to the same');
};

subtest 'reordering is logged' => sub {
    my $e2node = $t->node('logged order', 'e2node');
    my @author = map { $t->member() } 1 .. 4;
    my @name = map { $t->title($_) } @author;
    my @writeup = map { $t->writeup($e2node, $author[$_], publishtime => "2020-01-0" . ($_ + 1)) } 0 .. 3;
    my $logged = sub {
        return $DB->{dbh}->selectcol_arrayref("SELECT CONCAT(seclog_user, ' ', seclog_details) FROM seclog
          WHERE seclog_event = ? AND seclog_subject = ? ORDER BY seclog_id", undef, SECLOG_WRITEUP_REORDER, $e2node);
    };
    my @expected;
    my $editor = $t->editor;

    $as_editor->("/api/e2node/$e2node/reorder", { writeup_ids => [ @writeup[0, 2, 1, 3] ] });
    push @expected, "$editor Put in order by hand. Was: $name[1], $name[2]. Now: $name[2], $name[1]";
    is_deeply($logged->(), \@expected, 'who, and the writeups that moved, before and after');

    $as_editor->("/api/e2node/$e2node/reorder", { writeup_ids => [ @writeup[0, 2, 1, 3] ], lock_order => 1 });
    $as_editor->("/api/e2node/$e2node/repair", {});
    is_deeply($logged->(), \@expected, "not when it's saved as it was, or locked");

    $as_editor->("/api/e2node/$e2node/reorder", { reset_to_default => 1, lock_order => 0 });
    push @expected, "$editor Reset to the default order. Was: $name[2], $name[1]. Now: $name[1], $name[2]";
    is_deeply($logged->(), \@expected, 'a reset');

    $as_editor->("/api/e2node/$e2node/reorder", { writeup_ids => [ @writeup[3, 0, 1, 2] ] });
    $as_editor->("/api/e2node/$e2node/repair", {});
    push @expected, "$editor Put in order by hand. Was: " . join(', ', @name) . '. Now: ' . join(', ', @name[3, 0, 1, 2]),
        "$editor Repaired. Was: " . join(', ', @name[3, 0, 1, 2]) . '. Now: ' . join(', ', @name);
    is_deeply($logged->(), \@expected, 'a repair that changes it');

    my $moving = $t->writeup($t->node('moves in', 'e2node'), $author, publishtime => '2020-01-02 12:00:00');
    is($t->post($t->root, '/api/writeup_reparent/reparent', { new_e2node_id => $e2node, writeup_ids => [$moving] })->{moved_count}, 1, 'a writeup moves in');
    is_deeply($order->($e2node), [ @writeup[0, 1], $moving, @writeup[2, 3] ], '... to its place by age');
    is_deeply($logged->(), \@expected, "... and the others haven't changed order");

    $as_editor->("/api/e2node/$e2node/reorder", { writeup_ids => [ @writeup[1, 0], $moving, @writeup[2, 3] ] });
    my $title = $t->title($e2node);
    $t->post($t->root, '/api/e2nodes/bulk-rename', { renames => [ { from => $title, to => "$title again" } ] });
    is($t->title($e2node), "$title again", 'renamed with others');
    is_deeply($order->($e2node), [ @writeup[1, 0], $moving, @writeup[2, 3] ], '... it keeps its order');
};

subtest 'repairing an e2node' => sub {
    my $e2node = $t->node('repair', 'e2node');
    my $writeup = $t->writeup($e2node, $author);
    my $not_a_writeup = $t->node('stray', 'e2node');
    $DB->insertIntoNodegroup($t->fresh($e2node), -1, $not_a_writeup);
    $DB->sqlUpdate('node', { title => 'wrong ' . $t->stamp }, "node_id=$writeup");
    $DB->sqlUpdate('writeup', { parent_e2node => 0 }, "writeup_id=$writeup");
    $DB->getCache->incrementGlobalVersion($DB->getNodeById($writeup));
    ok(!$as_editor->("/api/e2node/$writeup/repair", {})->{success}, "only an e2node can be repaired");
    is($as_editor->("/api/e2node/$e2node/repair", { no_reorder => 1 })->{success}, 1, 'an editor repairs one');
    is_deeply($order->($e2node), [$writeup], "what isn't a writeup is out");
    is($t->title($writeup), $t->title($e2node) . ' (thing)', 'the writeup has its title back');
    is($t->field('parent_e2node', 'writeup', "writeup_id=$writeup"), $e2node, '... and its e2node');
};

subtest 'locking an e2node, and unlinking one' => sub {
    my ($e2node, $linked) = map { $t->node($_, 'e2node') } 'locked', 'linked';
    my $locked = sub { return $DB->sqlSelectHashref('nodelock_user, nodelock_reason', 'nodelock', "nodelock_node=$e2node") };
    $t->at_end(sub { $DB->sqlDelete('nodelock', "nodelock_node=$e2node"); $DB->sqlDelete('firmlink_note', "from_node=$e2node") });
    my $path = "/api/e2node/$e2node/lock";
    $t->refused(\@below_editor, $path, { action => 'lock', reason => 'no' }, { status => 401 });
    ok(!$as_editor->($path, { action => 'lock' })->{success}, 'a lock needs a reason');
    ok(!$as_editor->($path, { action => 'weld' })->{success}, '... and is on or off');
    ok(!$locked->(), 'it is not locked');
    is($as_editor->($path, { action => 'lock', reason => 'enough' })->{success}, 1, 'an editor locks it');
    ok(!$as_editor->($path, { action => 'lock', reason => 'more' })->{success}, '... once');
    is_deeply($locked->(), { nodelock_user => $t->editor, nodelock_reason => 'enough' }, '... which is saved, with who and why');
    $t->refused(\@below_editor, $path, { action => 'unlock' }, { status => 401 });
    is($as_editor->($path, { action => 'unlock' })->{success}, 1, 'an editor unlocks it');
    ok(!$locked->(), '... for good');

    my $firmlinks = sub { return $t->count('links', "from_node=$e2node AND to_node=$linked AND linktype=" . $id_of->('firmlink', 'linktype')) };
    $as_editor->("/api/e2node/$e2node/firmlink", { to_node => $t->title($linked), note_text => 'see' });
    $t->refused(\@below_editor, "/api/e2node/$e2node/firmlink/$linked", undef, { status => 401, method => 'delete' });
    ok(!$as_editor->("/api/e2node/$e2node/firmlink/$linked", {})->{success}, 'a POST does nothing to a firmlink');
    is($firmlinks->(), 1, '... which stays until');
    is($t->delete($t->editor, "/api/e2node/$e2node/firmlink/$linked")->{success}, 1, 'an editor removes it');
    is($firmlinks->() + $t->count('firmlink_note', "from_node=$e2node"), 0, '... with its note');
    ok(!$t->delete($t->editor, "/api/e2node/$e2node/firmlink/$linked")->{success}, '... once');
};

subtest 'New Writeups' => sub {
    my $writeup = $t->writeup($t->node('new', 'e2node'), $author);
    Everything::Node::writeup->refresh_new_writeups;
    my $listed = sub { my ($as) = @_; my $list = $t->get($as, '/api/newwriteups'); return scalar grep { $_->{node_id} == $writeup } ref $list eq 'ARRAY' ? @$list : () };
    my @readers = (undef, $member, $t->editor);
    my $seen = sub { return [ map { $listed->($_) } @readers ] };
    is_deeply($seen->(), [ 1, 1, 1 ], 'a new writeup is listed for a guest, a member and an editor');

    $t->refused(\@below_editor, "/api/hidewriteups/$writeup/action/hide", {}, { status => 401 });
    $as_editor->("/api/hidewriteups/$member/action/hide", {});
    is($t->status, 401, 'only a writeup can be hidden');
    is_deeply($seen->(), [ 1, 1, 1 ], 'it is still listed');
    ok($as_editor->("/api/hidewriteups/$writeup/action/hide", {})->{notnew}, 'an editor hides it');
    is($t->field('notnew', 'writeup', "writeup_id=$writeup"), 1, '... which is saved');
    is_deeply($seen->(), [ 0, 0, 1 ], '... so only editors see it');
    $as_editor->("/api/hidewriteups/$writeup/action/show", {});
    is_deeply($seen->(), [ 1, 1, 1 ], 'shown again, everyone does');

    $DB->sqlUpdate('node', { reputation => $Everything::CONF->writeuplowrepthreshold - 1 }, "node_id=$writeup");
    $DB->getCache->incrementGlobalVersion($t->fresh($writeup));
    Everything::Node::writeup->refresh_new_writeups;
    is_deeply($seen->(), [ 0, 0, 1 ], 'one with a very low reputation is for editors only, too');
};

subtest 'giving writeups to someone else' => sub {
    my $heir = $t->member(vars => { numwriteups => 2 });
    my ($mine, $not_mine) = map { $t->node($_, 'e2node') } 'given', 'not mine';
    my ($given, $other) = ($t->writeup($mine, $author), $t->writeup($not_mine, $member));
    my $owner = sub { my ($id) = @_; return $t->field('author_user', 'node', "node_id=$id") };
    $APP->node_by_id($_)->recount_writeups for $author, $heir;
    my $before = $t->vars($author)->{numwriteups};
    my $request = { user_from => $t->title($author), user_to => $t->title($heir), namelist => join("\n", map { $t->title($_) } $mine, $not_mine) . "\nno such e2node $$" };
    $t->refused(\@below_editor, '/api/renunciation/transfer', $request);
    ok(!$as_editor->('/api/renunciation/transfer', { %$request, user_to => "nobody $$" })->{success}, 'the heir has to exist');
    is($owner->($given), $author, 'nothing changed hands');

    my $r = $as_editor->('/api/renunciation/transfer', $request);
    is_deeply([ map { scalar @{ $r->{$_} || [] } } qw(reparented no_writeup nonexistent) ], [ 1, 1, 1 ], 'an editor gives one away, and hears about the others') or diag(explain($r));
    is($owner->($given), $heir, '... which is saved');
    is($owner->($other), $member, "... and nobody else's");
    is_deeply([ map { $t->vars($_)->{numwriteups} } $author, $heir ], [ $before - 1, 1 ], 'both writeup counts follow');
    $t->moved($author, $had, {}, '... and no balance does');
};

subtest 'deleting an e2node' => sub {
    my $e2node = $t->node('doomed', 'e2node');
    my $writeup = $t->writeup($e2node, $author);
    my $title = $t->title($e2node);
    $DB->sqlInsert('newwriteup', { node_id => $writeup, notnew => 0 });
    my $bookmark = { from_node => $member, to_node => $writeup, linktype => $id_of->('bookmark', 'linktype') };
    $DB->sqlInsert('links', $bookmark);
    $APP->node_by_id($author)->recount_writeups;
    my $before = $t->vars($author)->{numwriteups};
    my $listed = sub { return $t->count('nodegroup', "node_id=$writeup") + $t->count('newwriteup', "node_id=$writeup") + $t->count('links', "to_node=$writeup") };

    # The site's own tools only delete empty ones
    like($as_editor->("/api/nodes/$e2node/action/delete", {})->{error}, qr/Has writeups/, "one with writeups can't be deleted from its page");
    is($as_editor->('/api/nodeshells/delete', { nodeshells => [$title] })->{results}[0]{status}, 'not_empty', '... or as a nodeshell');
    is($listed->(), 3, 'so it is all still there');
    $t->refused(\@below_editor, '/api/nodeshells/delete', { nodeshells => [ $t->title($t->node('shell', 'e2node')) ] });
    is($t->count('node', 'title=' . $DB->quote($t->stamp . ' shell')), 1, "an empty one isn't a member's to delete");
    is($as_editor->('/api/nodeshells/delete', { nodeshells => [ '[' . $t->stamp . ' shell]' ] })->{results}[0]{status}, 'deleted', '... but is an editor\'s');
    is($t->count('node', 'title=' . $DB->quote($t->stamp . ' shell')), 0, '... and is gone');

    ok(!$DB->nukeNode($t->fresh($e2node), $t->fresh($author)), 'its author may not delete it');
    ok($DB->nukeNode($t->fresh($e2node), $t->fresh($t->editor)), 'deleted by an editor anyway,');
    is($t->count('node', "node_id=$e2node"), 0, 'it is gone');
    my $draft = $t->fresh($writeup);
    is($draft->{type}{title}, 'draft', '... and its writeup is a draft again');
    is($draft->{author_user}, $author, "... still its author's");
    is($draft->{doctext}, 'A writeup.', '... with its text');
    is($draft->{title}, $title, '... under the title it had');
    is($t->field('publication_status', 'draft', "draft_id=$writeup"), $id_of->('removed', 'publication_status'), '... marked as removed');
    is($t->count('writeup', "writeup_id=$writeup"), 0, '... with no writeup row');
    is($listed->(), 0, 'nothing lists or links it any more');
    is($t->count('nodenote', "nodenote_nodeid=$writeup AND notetext LIKE '%parent node deleted%'"), 1, 'a note says why');
    is($t->logged("[$title] by%parent node deleted"), 1, '... and so does the log');
    $t->moved($author, $had, { experience => -5 }, 'its author loses the 5 XP for it, and nothing else');
    is($t->vars($author)->{numwriteups}, $before - 1, '... and it no longer counts');
};

subtest 'deleting a writeup' => sub {
    my $now = $t->balances($author);
    my $e2node = $t->node('remains', 'e2node');
    my ($writeup, $other) = map { $t->writeup($e2node, $author) } 1 .. 2;
    ok(!$DB->nukeNode($t->fresh($writeup), $t->fresh($_)), 'not by ' . $t->title($_)) for $author, $t->editor;
    is_deeply($order->($e2node), [ $writeup, $other ], 'both are there');
    ok($DB->nukeNode($t->fresh($writeup), $t->fresh($t->root)), 'by an admin,');
    is($t->count('node', "node_id=$writeup") + $t->count('writeup', "writeup_id=$writeup"), 0, 'it is gone');
    is_deeply($order->($e2node), [$other], '... from its e2node too, which keeps the other');
    is($t->fresh($other)->{type}{title}, 'writeup', '... as it was');
    is($t->count('tomb', "node_id=$writeup"), 1, 'the tomb has a copy');
    $t->moved($author, $now, { experience => -5 }, 'its author loses the 5 XP for it');
};

$t->nobody_visited;
done_testing();
