#!/usr/bin/perl
# Publishing a draft (#5069): who may, as whom and as which type, where the writeup goes in its e2node,
# and what happens around it. Then taking one down again (#5072). t/065 and t/051 cover the APIs that ask for it.
use strict;
use warnings;
use FindBin;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5), "$FindBin::Bin/lib";
use Test::More;
use JSON;
use Everything;
use TestSeed;

initEverything 'everything';
plan skip_all => 'dev only' unless $APP->inDevEnvironment;

my $root = $DB->getNode('root', 'user');
my (@nodes, $made);
END {
    if ($DB) {
        foreach my $id (reverse @nodes) {
            $DB->sqlDelete('nodenote', "nodenote_nodeid=$id");
            $DB->sqlDelete('newwriteup', "node_id=$id");
            my $node = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($node, -1);
        }
        TestSeed::cleanup($DB);
        Everything::Node::writeup->refresh_new_writeups;
    }
}

sub named  { return $APP->node_by_name(@_) || BAIL_OUT("there's no $_[1] '$_[0]'") }
sub member { return $APP->get_blessed_node(TestSeed::make_user($DB, $APP, label => $_[0], experience => $_[1] // 50000, numwriteups => 100)) }

sub e2node {
    my $id = $DB->insertNode("Publishing test $$ " . ++$made, 'e2node', $root);
    push @nodes, $id;
    return $APP->node_by_id($id);
}

sub draft {
    my ($author, $text) = @_;
    my $id = $DB->insertNode("Publishing test draft $$ " . ++$made, 'draft', $author->NODEDATA, { doctext => $text // '<p>Words.</p>' });
    push @nodes, $id;
    return $APP->node_by_id($id);
}

sub row   { my ($what, $table, $id) = @_; return $DB->sqlSelectHashref($what, $table, "${table}_id=$id") }
sub order { my ($e2node) = @_; return $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id=? ORDER BY orderby', undef, $e2node->node_id) }
sub xp    { my ($user) = @_; return $DB->sqlSelect('experience', 'user', 'user_id=' . $user->node_id) }

my %type   = map { $_ => named($_, 'writeuptype') } qw(thing idea lede definition);
my $editor = named('genericeditor', 'user');
my $admin  = $APP->get_blessed_node($root);
my $guest  = named('Guest User', 'user');
my $webster = named('Webster 1913', 'user');

subtest 'who may publish' => sub {
    my $writer = member('mayor');
    ok($writer->can_publish, 'a member may');
    ok(!$guest->can_publish, 'a guest may not');

    $DB->sqlInsert('nodelock', { nodelock_node => $writer->node_id, nodelock_user => $root->{node_id}, nodelock_reason => 'test' });
    ok(!$writer->can_publish, "nor someone on Node Forbiddance");
    $DB->sqlDelete('nodelock', 'nodelock_node=' . $writer->node_id);

    my $suspension = named('writeup', 'sustype');
    $DB->sqlInsert('suspension', { suspension_user => $writer->node_id, suspension_sustype => $suspension->node_id, suspendedby_user => $root->{node_id} });
    ok(!$writer->can_publish, 'nor someone suspended from writing');
    $DB->sqlDelete('suspension', 'suspension_user=' . $writer->node_id);
    ok($writer->can_publish, 'and when that ends they may again');
};

subtest 'the accounts someone may publish as' => sub {
    my $writer = member('another');
    is_deeply([map { $_->{title} } @{$writer->publish_as_accounts}], ['everyone'], 'a member: everyone');
    is_deeply($guest->publish_as_accounts, [], 'a guest: none');
    is_deeply(member('level0', 0)->publish_as_accounts, [], 'someone at level 0: none');
    is_deeply([grep { $_ ne 'Virgil' } map { $_->{title} } @{$admin->publish_as_accounts}],
        ['everyone', 'Cool Man Eddie', 'EDB', 'Klaproth', 'Webster 1913'], "an editor: the site's own too, everyone first");

    is($writer->can_publish_as('everyone'), named('everyone', 'user')->node_id, "gives the account's id");
    is($writer->can_publish_as($_ ), 0, 'and 0 for ' . ($_ // 'nothing')) foreach 'Klaproth', 'root', '', undef;
    is($admin->can_publish_as('Klaproth'), named('Klaproth', 'user')->node_id, 'an editor may be Klaproth');
};

subtest 'who may choose a writeup type' => sub {
    my $writer = member('typist');
    my $virgil = named('Virgil', 'user');
    foreach my $case (
        # type, who, the type it has now, whether they may
        ['thing',      $writer,  undef,        1],
        ['thing',      $writer,  'lede',       1],
        ['definition', $writer,  undef,        0],
        ['definition', $writer,  'lede',       0],
        ['definition', $writer,  'definition', 1],
        ['lede',       $writer,  undef,        0],
        ['lede',       $writer,  'thing',      0],
        ['lede',       $writer,  'Lede',       1],
        ['lede',       $guest,   undef,        0],
        ['lede',       $editor,  undef,        1],
        ['definition', $editor,  'thing',      1],
        ['definition', $webster, undef,        1],
        ['lede',       $virgil,  undef,        1],
    ) {
        my ($name, $user, $current, $may) = @$case;
        is($type{$name}->can_be_chosen_by($user, $current), $may,
            $user->title . ($may ? ' may' : " may not") . " choose $name for one that's " . ($current // 'new'));
    }
};

subtest 'publishing' => sub {
    my $writer = member('writer');
    my ($e2node, $draft) = (e2node(), draft($writer));
    my $id = $draft->node_id;
    $draft->attach_to($e2node->node_id);
    my $before = xp($writer);

    my $result = $draft->publish($writer, $e2node, $type{idea}, { feedback_policy_id => 7 });
    my $writeup = $result->{writeup};
    isa_ok($writeup, 'Everything::Node::writeup');
    is($writeup->type->title, 'writeup', "it's a writeup");
    is($writeup->title, $e2node->title . ' (idea)', 'titled after its e2node and type');
    is($writeup->parent->node_id, $e2node->node_id, 'in the e2node');
    is_deeply(order($e2node), [$id], 'which lists it');
    ok(!$draft->attached_to, 'and is no longer attached to as a draft');
    is($writeup->author_user, $writer->node_id, 'by its author');
    is(row('feedback_policy_id', 'writeup', $id)->{feedback_policy_id}, 7, 'with its feedback policy');
    is_deeply(row('publication_status, collaborators', 'draft', $id), { publication_status => 0, collaborators => '' }, 'nobody else works on it now');
    is($DB->sqlSelect('notnew', 'newwriteup', "node_id=$id"), 0, 'in New Writeups');
    is(xp($writer), $before + 5, 'the author earns 5 XP');
    is($APP->getVars($DB->getNodeById($writer->node_id, 'force'))->{lastnoded}, $id, "and it's the last thing they noded");
    ok($DB->sqlSelect('COUNT(*)', 'nodenote', 'nodenote_nodeid=' . $e2node->node_id . " AND notetext LIKE 'Published from draft%'"), 'the e2node has a note of it');

    my $second = draft($writer);
    is_deeply($second->publish($writer, $e2node, $type{thing}, {}), { error => 'already_have_writeup', writeup_id => $id }, 'one each');
    is($DB->sqlSelect('type_nodetype', 'node', 'node_id=' . $second->node_id), $DB->getType('draft')->{node_id}, "so the second's still a draft");
    is(xp($writer), $before + 5, 'and earns nothing');

    ok($second->publish($writer, e2node(), $type{thing}, { notnew => 1 })->{writeup}, 'but it can go somewhere else');
    is($DB->sqlSelect('notnew', 'newwriteup', 'node_id=' . $second->node_id), 1, 'and be kept out of New Writeups');
};

subtest 'as another account' => sub {
    my $writer = member('ghost');
    my ($everyone, $draft, $before) = (named('everyone', 'user'), draft($writer), xp($writer));
    my $writeup = $draft->publish($writer, e2node(), $type{thing}, { author_id => $everyone->node_id })->{writeup};
    is($writeup->author_user, $everyone->node_id, "it's by that account");
    is(xp($writer), $before, "and its writer doesn't earn anything");
};

subtest 'where it goes' => sub {
    my $e2node = e2node();
    my ($first, $second, $dictionary, $later, $lede) =
        map { draft($_) } member('first'), member('second'), $webster, member('later'), $editor;
    $_->publish($_->author, $e2node, $type{thing}, {}) foreach $first, $second;
    is_deeply(order($e2node), [map { $_->node_id } $first, $second], 'after the ones already there');

    $dictionary->publish($webster, $e2node, $type{definition}, {});
    $later->publish($later->author, $e2node, $type{thing}, {});
    $lede->publish($editor, $e2node, $type{lede}, {});
    is_deeply(order($e2node), [map { $_->node_id } $lede, $first, $second, $later, $dictionary], 'but a lede first, and Webster 1913 last');
};

subtest 'putting a removed one back' => sub {
    my $writer = member('returned');
    my ($e2node, $draft, $before) = (e2node(), draft($writer), xp($writer));
    my $id = $draft->node_id;
    $DB->sqlUpdate('node', { createtime => '2004-05-06 07:08:09' }, "node_id=$id");
    $DB->sqlInsert('coolwriteups', { coolwriteups_id => $id, cooledby_user => $editor->node_id });
    $draft = $APP->get_blessed_node($DB->getNodeById($id, 'force'));

    my $writeup = $draft->republish($editor, $e2node, $type{thing})->{writeup};
    is($writeup->publishtime, '2004-05-06 07:08:09', 'it has its old date');
    is(row('cooled', 'writeup', $id)->{cooled}, 1, 'and its C!s');
    is($writeup->author_user, $writer->node_id, 'and its author');
    is($DB->sqlSelect('notnew', 'newwriteup', "node_id=$id"), 1, "and isn't in New Writeups");
    is(xp($writer), $before + 5, 'its author has their 5 XP back');
    ok($DB->sqlSelect('COUNT(*)', 'nodenote', 'nodenote_nodeid=' . $e2node->node_id . " AND notetext LIKE 'Republished writeup by " . $writer->title . "%'"), 'the e2node has a note of it');
    $DB->sqlDelete('coolwriteups', "coolwriteups_id=$id");
};

subtest "if it can't be finished, nothing changes" => sub {
    my $writer = member('unlucky');
    my ($e2node, $draft, $before) = (e2node(), draft($writer), xp($writer));
    my $id = $draft->node_id;
    my $node = row('*', 'node', $id);

    # The last step fails
    my $insert = \&Everything::NodeBase::sqlInsert;
    no warnings 'redefine';
    local *Everything::NodeBase::sqlInsert = sub { die "no room\n" if $_[1] eq 'newwriteup'; goto &$insert };

    is_deeply($draft->publish($writer, $e2node, $type{thing}, {}), { error => 'publish_failed' }, 'says so');
    is_deeply(row('*', 'node', $id), $node, "it's a draft still");
    ok(!row('writeup_id', 'writeup', $id), "with no writeup");
    is_deeply(order($e2node), [], "not in the e2node");
    is_deeply($APP->node_by_id($e2node->node_id)->group // [], [], "nor in this worker's copy of it");
    is(xp($writer), $before, 'and earns nothing');
    ok($DB->{dbh}->{AutoCommit}, 'and later changes are saved as usual');
};

sub status { my ($id) = @_; my $s = row('publication_status', 'draft', $id)->{publication_status}; return $s ? $DB->getNodeById($s)->{title} : '' }
sub published { my ($user, $e2node) = @_; return draft($user)->publish($user, $e2node, $type{thing}, {})->{writeup} }

subtest 'back to drafts' => sub {
    my ($writer, $e2node) = (member('regret'), e2node());
    my $writeup = published($writer, $e2node);
    my ($id, $title, $before) = ($writeup->node_id, $writeup->title, xp($writer));
    $DB->sqlInsert('coolwriteups', { coolwriteups_id => $id, cooledby_user => $editor->node_id });

    ok($writeup->remove($writer), 'its author takes it back');
    my $draft = $APP->node_by_id($id);
    is($draft->type->title, 'draft', "it's a draft");
    is_deeply([$draft->title, status($id), $draft->attached_to || 0], [$title, 'private', 0], '... of their own, with the title it had, for nowhere in particular');
    is_deeply(order($e2node), [], '... and out of the e2node');
    is(xp($writer), $before - 5, 'they lose the XP');
    is($DB->sqlSelect('COUNT(*)', 'coolwriteups', "coolwriteups_id=$id"), 1, 'it keeps its C!s');
    is($APP->node_by_id($e2node->node_id)->notes->[0]{notetext}, 'Returned to drafts by author', 'the e2node has a note of it');
    $DB->sqlDelete('coolwriteups', "coolwriteups_id=$id");

    my $again = published($writer, $e2node);
    ok($again->remove($editor, 'to see'), 'an editor takes one down');
    is_deeply([status($again->node_id), $APP->node_by_id($again->node_id)->attached_to], ['removed', $e2node->node_id], "it's marked as removed, and attached to the e2node");
    is($APP->node_by_id($e2node->node_id)->notes->[0]{notetext}, 'Removed: to see', '... whose note says why');
};

subtest 'losing its e2node, or its text' => sub {
    my ($writer, $other, $e2node) = (member('gone'), member('passerby'), e2node());
    my $writeup = published($writer, $e2node);
    my $id = $writeup->node_id;
    is($writeup->unpublish($other, 'no'), 0, "it isn't anyone's to unpublish");
    is($APP->node_by_id($id)->type->title, 'writeup', '... and is still up');
    ok($writeup->unpublish($writer, 'blanked'), 'its author may');
    my $draft = $APP->node_by_id($id);
    is_deeply([$draft->type->title, $draft->title, status($id)], ['draft', $e2node->title, 'removed'], "it's a removed draft, with the e2node's title");
    is($draft->notes->[0]{notetext}, 'Removed by author: blanked', '... and its own note says why');
    is($draft->unpublish($writer, 'again'), 0, 'a draft has nothing to unpublish');
};

subtest 'if taking one down fails partway' => sub {
    my ($writer, $e2node) = (member('stuck'), e2node());
    my $writeup = published($writer, $e2node);
    my $before = xp($writer);
    my $id = $writeup->node_id;

    my $delete = \&Everything::NodeBase::sqlDelete;
    no warnings 'redefine';
    local *Everything::NodeBase::sqlDelete = sub { die "stuck\n" if $_[1] eq 'nodegroup'; goto &$delete };

    is($writeup->remove($writer), 0, 'says so');
    is($APP->node_by_id($id)->type->title, 'writeup', "it's a writeup still");
    is_deeply([row('parent_e2node', 'writeup', $id)->{parent_e2node}, status($id)], [$e2node->node_id, ''], '... where it was, with no status');
    is_deeply(order($e2node), [$id], '... and in the e2node');
    is(xp($writer), $before, 'its author loses nothing');
};

subtest 'which take votes' => sub {
    my ($writer, $e2node) = (member('voted'), e2node());
    my $writeup = published($writer, $e2node);
    ok($writeup->takes_votes, 'a writeup does');
    $APP->setParameter($writeup->NODEDATA, $root, 'prevent_vote', 1);
    ok(!$writeup->takes_votes, 'one marked prevent_vote does not');
    $APP->delParameter($writeup->NODEDATA, $root, 'prevent_vote');
    $APP->setParameter($e2node->NODEDATA, $root, 'prevent_vote', 1);
    ok(!$writeup->takes_votes, 'nor one in an e2node that is');
    $APP->delParameter($e2node->NODEDATA, $root, 'prevent_vote');
    ok($writeup->takes_votes, 'and with neither it does again');
};

subtest 'who hears about it' => sub {
    my ($writer, $fan, $quiet) = map { member($_) } qw(star fan quiet);
    my $follows = named('favorite', 'linktype')->node_id;
    my $notice  = named('favorite', 'notification')->node_id;
    my $newbie  = named('newbiewriteup', 'notification')->node_id;
    foreach my $follower ($fan, $quiet) {
        $DB->sqlInsert('links', { from_node => $follower->node_id, to_node => $writer->node_id, linktype => $follows });
    }
    $fan->set_vars({ %{$fan->VARS}, settings => encode_json({ notifications => { $notice => 1 } }) });
    $DB->sqlUpdate('node', { createtime => '2004-01-01' }, 'node_id=' . $writer->node_id);
    $writer = $APP->get_blessed_node($DB->getNodeById($writer->node_id, 'force'));

    my $told = sub {
        my ($notification, $who, $id) = @_;
        return $DB->sqlSelect('COUNT(*)', 'notified', "notification_id=$notification AND user_id=$who AND args LIKE '%$id%'");
    };
    my @published = map { draft($writer) } 1 .. 2;
    $_->publish($writer, e2node(), $type{thing}, {}) foreach @published;
    my ($first, $second) = map { $_->node_id } @published;

    is($told->($notice, $fan->node_id, $first), 1, 'a follower who asked to be told');
    is($told->($notice, $quiet->node_id, $first), 0, "not one who didn't");
    is($told->($newbie, $newbie, $first), 1, 'and editors, for a first writeup');
    is($told->($newbie, $newbie, $second), 0, 'but not for a second');

    $DB->sqlUpdate('node', { '-createtime' => 'NOW()' }, 'node_id=' . $writer->node_id);
    $writer = $APP->get_blessed_node($DB->getNodeById($writer->node_id, 'force'));
    my $third = draft($writer);
    $third->publish($writer, e2node(), $type{thing}, {});
    is($told->($newbie, $newbie, $third->node_id), 1, "unless they've just joined");

    $DB->sqlDelete('links', 'to_node=' . $writer->node_id . " AND linktype=$follows");
    $DB->sqlDelete('notified', "notification_id=$_ AND args LIKE '%" . $writer->node_id . "%'") foreach $notice, $newbie;
};

done_testing();
