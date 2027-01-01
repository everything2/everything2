#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 405_groups_and_their_nodes.t
#
# Usergroups, collaborations, polls and the site's documents (#4953), through the
# real app: who may change each, what is refused, and what is saved.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use WriteTest;

my $t = WriteTest->new('group') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my ($owner, $member, $joiner, $outsider) = map { $t->member() } 1 .. 4;
my $as_editor = sub { my (@request) = @_; return $t->post($t->editor, @request) };
my $as_admin  = sub { my (@request) = @_; return $t->post($t->root, @request) };
my $doctext   = sub { my ($id) = @_; return $t->field('doctext', 'document', "document_id=$id") };
my $members   = sub { my ($id) = @_; return $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id = ? ORDER BY orderby', undef, $id) };

# A group of our own: its owner and a member
my $group = $t->node('group', 'usergroup', $t->root, { doctext => 'About us' });
$DB->insertIntoNodegroup($t->fresh($group), -1, [ $owner, $member ]);
$DB->setNodeParam($t->fresh($group), 'usergroup_owner', $owner);
$t->at_end(sub { $DB->sqlDelete('nodeparam', "node_id=$group"); $DB->sqlDelete('weblog', "weblog_id=$group"); $DB->sqlDelete('message', "for_usergroup=$group") });

subtest 'a usergroup' => sub {
    my $do = sub { my ($as, $what, $body) = @_; return $t->post($as, "/api/usergroups/$group/action/$what", $body) };
    my @not_theirs = (guest => undef, member => $member, outsider => $outsider);
    $t->refused(\@not_theirs, "/api/usergroups/$group/action/$_->[0]", $_->[1], { status => 403 }) for
        [ adduser => [$joiner] ], [ removeuser => [$member] ], [ reorder => [ $member, $owner ] ], [ description => { doctext => 'Ours now' } ],
        [ transfer_ownership => { new_owner_id => $member } ];
    ok(!$do->($owner, 'adduser', $_)->{success} && !$t->count('nodegroup', "nodegroup_id=$group AND node_id=$joiner"), 'a list of names is refused') for { list => [$joiner] }, ['joiner'];
    ok(!$do->($owner, 'reorder', [ $member, $outsider ])->{success}, 'an order with someone from outside is refused');
    ok(!$do->($owner, 'removeuser', [$owner])->{success}, "the owner can't be removed");
    ok(!$do->($owner, 'transfer_ownership', { new_owner_id => $outsider })->{success}, 'or hand it to someone outside');
    is_deeply($members->($group), [ $owner, $member ], 'the members are who they were');
    is($doctext->($group), 'About us', '... and so is the description');

    $do->($owner, 'adduser', [ $joiner, $member, $t->node('no user', 'e2node') ]);
    is_deeply($members->($group), [ $owner, $member, $joiner ], 'the owner adds a member, once, and only members');
    is($do->($owner, 'reorder', [ $joiner, $member, $owner ])->{success}, 1, 'puts them in order');
    is_deeply($members->($group), [ $joiner, $member, $owner ], '... which is saved');
    is($do->($owner, 'description', { doctext => 'All about us' })->{success}, 1, 'describes it');
    is($doctext->($group), 'All about us', '... which is saved');
    is($do->($joiner, 'leave', {})->{success}, 1, 'someone leaves');
    is_deeply($members->($group), [ $member, $owner ], '... and nobody else');
    $do->($outsider, 'leave', {});
    is($t->status, 400, "an outsider can't");
    $do->($t->editor, 'adduser', [$joiner]);
    is_deeply($members->($group), [ $member, $owner, $joiner ], 'an editor adds them again');
    $do->($t->editor, 'removeuser', [$joiner]);
    is_deeply($members->($group), [ $member, $owner ], '... and takes them out');
    is($do->($owner, 'transfer_ownership', { new_owner_id => $member })->{success}, 1, 'the owner hands it over');
    is($t->field('paramvalue', 'nodeparam', "node_id=$group AND paramkey='usergroup_owner'"), $member, '... which is saved');
    $t->refused([ 'former owner' => $owner ], "/api/usergroups/$group/action/description", { doctext => 'Mine' }, { status => 403 });
};

subtest q(a usergroup's weblog) => sub {
    my $post = $t->node('news', 'document');
    my $entry = sub { return $DB->sqlSelectHashref('linkedby_user, removedby_user', 'weblog', "weblog_id=$group AND to_node=$post") };
    $t->refused([ guest => undef, outsider => $outsider ], "/api/weblog/$group", { to_node => $post });
    ok(!$t->post($owner, "/api/weblog/$group", { to_node => $_->[1] })->{success}, "$_->[0] can't be an entry") for [ 'nothing', 0 ], [ 'an e2node', $t->node('not news', 'e2node') ], [ 'the group itself', $group ];
    ok(!$entry->(), 'nothing was added');
    is($t->post($owner, "/api/weblog/$group", { to_node => $post })->{success}, 1, 'a member adds an entry') for 1, 2;
    is($t->count('weblog', "weblog_id=$group"), 1, '... once');
    is_deeply($entry->(), { linkedby_user => $owner, removedby_user => 0 }, '... in their name');

    for my $as (undef, $outsider) {
        ok(!$t->route->delete($as, "/api/weblog/$group/$post")->{success}, ($as ? 'an outsider' : 'a guest') . " can't take it off");
    }
    $t->refused([ guest => undef, member => $owner, editor => $t->editor ], '/api/usergrouppicks/unlink', { weblog_id => $group, node_id => $post });
    is($entry->()->{removedby_user}, 0, 'it is still there');
    is($t->route->delete($owner, "/api/weblog/$group/$post")->{success}, 1, 'the one who added it does');
    is($entry->()->{removedby_user}, $owner, '... in their name');
    ok(!$t->route->delete($owner, "/api/weblog/$group/$post")->{success}, '... once');
    $t->post($owner, "/api/weblog/$group", { to_node => $post });
    is($entry->()->{removedby_user}, 0, 'and puts it back');
    is($as_admin->('/api/usergrouppicks/unlink', { weblog_id => $group, node_id => $post })->{success}, 1, 'an admin unlinks it');
    is($entry->()->{removedby_user}, $t->root, '... in their name');
};

subtest q(a usergroup's archived messages) => sub {
    $DB->sqlInsert('message', { for_user => $group, for_usergroup => $group, author_user => $member, msgtext => 'archived', -tstamp => q('2020-05-05 00:00:00') });
    my $archived = $t->field('message_id', 'message', "for_user=$group");
    $DB->sqlInsert('message', { for_user => $outsider, author_user => $member, msgtext => 'private' });
    my $private = $t->field('message_id', 'message', "for_user=$outsider AND msgtext='private'");
    my $copy = sub { my ($as, %o) = @_; return $t->post($as, '/api/usergroup_message_archive/copy', { group => $t->title($group), message_ids => [ $archived, $private, 'x' ], %o }) };
    ok(!$copy->($member)->{success}, "a group that doesn't archive has none to copy");
    $DB->setNodeParam($t->fresh($group), 'allow_message_archive', 1);
    ok(!$copy->($_)->{success}, 'nor may ' . ($_ ? 'an outsider' : 'a guest')) for undef, $outsider;
    ok(!$copy->($member, group => "no group $$")->{success}, 'the group has to exist');
    is($t->count('message', "for_user=$member"), 0, 'nothing was copied');
    is($copy->($member)->{copied_count}, 1, 'a member copies one, and only what is in the archive');
    is($t->field('CONCAT(msgtext, tstamp)', 'message', "for_user=$member"), 'archived2020-05-05 00:00:00', '... to their inbox, as it was');
    is($t->count('message', "message_id=$archived AND for_user=$group"), 1, '... and the archive keeps it');
};

subtest 'a collaboration' => sub {
    my $id = $t->node('collaboration', 'collaboration', $owner, { doctext => 'draft one' });
    my $do = sub { my ($as, $what, $body) = @_; return $t->post($as, "/api/collaborations/$id/action/$what", $body) };
    my @outside = (member => $member, outsider => $outsider);
    $t->refused([ guest => undef, @outside ], "/api/collaborations/$id/action/save", { doctext => 'mine' }, { guest => 401 });
    $t->refused([ guest => undef, @outside ], "/api/collaborations/$id/action/addmember", { name => $t->title($member) }, { guest => 401 });
    ok(!$do->($t->editor, 'addmember', { name => "nobody $$" })->{success}, 'a name nobody has is refused');
    is($doctext->($id), 'draft one', 'nothing was saved');
    is_deeply($members->($id), [], '... and nobody joined');

    is($do->($t->editor, 'addmember', { name => $t->title($member) })->{success}, 1, 'an editor adds a member');
    ok(!$do->($t->editor, 'addmember', { name => $t->title($member) })->{success}, '... once');
    is_deeply($members->($id), [$member], '... which is saved');
    is($do->($member, 'save', { doctext => 'draft two', public => 1 })->{success}, 1, 'they write in it');
    is($doctext->($id), 'draft two', '... which is saved');
    is_deeply($DB->sqlSelectHashref('public, lockedby_user', 'collaboration', "collaboration_id=$id"), { public => 1, lockedby_user => $member }, '... and locks it for them');
    $do->($t->editor, 'addmember', { name => $t->title($joiner) });
    like($do->($joiner, 'save', { doctext => 'draft three' })->{error}, qr/locked/, 'another member has to wait');
    is($do->($t->editor, 'removemember', { node_id => $member })->{success}, 1, 'an editor removes the first');
    ok(!$do->($member, 'save', { doctext => 'draft four' })->{success}, '... who can no longer write');
    is($doctext->($id), 'draft two', 'so it is as they left it');

    $t->refused([ guest => undef, @outside ], "/api/collaborations/$id/action/delete", {}, { status => 403, guest => 401 });
    is($t->count('node', "node_id=$id"), 1, "it isn't theirs to delete");
    is($do->($t->root, 'delete', {})->{success}, 1, 'an admin deletes it');
    is($t->count('node', "node_id=$id") + $t->count('nodegroup', "nodegroup_id=$id"), 0, '... with its members');
};

subtest 'polls' => sub {
    my %poll = (title => 'poll ' . $t->stamp, question => 'Which?', options => [ 'This', 'That' ]);
    my $make = sub { my ($as, %o) = @_; my $r = $t->post($as, '/api/poll_creator/create', { %poll, %o }); $t->adopt($r->{poll_id}); return $r };
    $t->refused([ guest => undef ], '/api/poll_creator/create', \%poll, { status => 401 });
    ok(!$make->($member, %$_)->{success}, "refused: no or a bad @{[ keys %$_ ]}") for { title => ' ' }, { title => 'x' x 65 }, { question => '' }, { options => ['One'] }, { options => [ 'One', 'x' x 256 ] };
    my $id = $make->($member)->{poll_id};
    ok($id, 'a member makes a poll') or return;
    ok(!$make->($outsider)->{success}, '... and nobody makes another with its title');
    my $row = sub { return $DB->sqlSelectHashref('poll_status, poll_author, question, e2poll_results, totalvotes', 'e2poll', "e2poll_id=$id") };
    is_deeply($row->(), { poll_status => 'new', poll_author => $member, question => 'Which?', e2poll_results => '0,0,0', totalvotes => 0 }, 'it waits for an admin');
    is($doctext->($id), "This\n\nThat\n\nNone of the above", '... with a way out');

    my $vote = sub { my ($as, $choice) = @_; return $t->post($as, '/api/poll/vote', { poll_id => $id, choice => $choice }) };
    $vote->($joiner, 0);
    is($t->status, 400, 'a new poll takes no votes');
    # Open, not current: there is one current poll for the whole site
    my $node = $t->fresh($id);
    $node->{poll_status} = 'open';
    $DB->updateNode($node, -1);
    ok(!$vote->(undef, 0)->{success}, 'nor does an open one from guests');
    ok(!$vote->($joiner, $_)->{success}, "... or for choice '$_'") for 3, -1, 'x';
    is($t->count('pollvote', "pollvote_id=$id"), 0, 'nothing was counted');
    is($vote->($joiner, 1)->{success}, 1, 'a member votes');
    is($vote->($joiner, 0)->{previous_vote}, 1, '... once');
    is($vote->($outsider, 1)->{success}, 1, 'and so does another');
    is_deeply([ @{ $row->() }{qw(e2poll_results totalvotes)} ], [ '0,2,0', 2 ], 'both are counted');

    my @below_admin = (guest => undef, author => $member, editor => $t->editor);
    $t->refused(\@below_admin, '/api/poll/delete_vote', { poll_id => $id, voter_user => $joiner }, { status => 403 });
    my $taken_back = $as_admin->('/api/poll/delete_vote', { poll_id => $id, voter_user => $joiner });
    is($taken_back->{deleted_count}, 1, 'an admin takes back a vote');
    is_deeply([ @{$taken_back}{qw(e2poll_results new_total)} ], [ [0, 1, 0], 1 ], '... and gets the new tally');
    is_deeply([ @{ $row->() }{qw(e2poll_results totalvotes)} ], [ '0,1,0', 1 ], '... which is no longer counted');
    $t->refused(\@below_admin, '/api/polls/delete', { poll_id => $id });
    ok(!$as_admin->('/api/polls/delete', { poll_id => $group })->{success}, 'only polls are deleted here');
    is($t->count('node', "node_id IN ($id, $group)"), 2, 'both are still there');
    is($as_admin->('/api/polls/delete', { poll_id => $id })->{success}, 1, 'an admin deletes the poll');
    is($t->count('node', "node_id=$id") + $t->count('pollvote', "pollvote_id=$id"), 0, '... and its votes');
};

subtest 'documents, clients and recordings' => sub {
    my @not_theirs = (guest => undef, member => $outsider);
    my $doc = $t->node('document', 'document', $t->root, { doctext => 'The rules' });
    $t->refused(\@not_theirs, "/api/documents/$doc", { doctext => 'No rules' }, { guest => 401, method => 'put' });
    ok(!$t->put($t->editor, "/api/documents/$doc", {})->{success}, 'a document needs a text');
    ok(!$t->put($t->root, "/api/documents/$outsider", { doctext => 'x' })->{success}, "and a homenode isn't one");
    is($doctext->($doc), 'The rules', 'the document is as it was');
    is($t->put($t->editor, "/api/documents/$doc", { doctext => 'New rules' })->{success}, 1, 'an editor edits it');
    is($doctext->($doc), 'New rules', '... which is saved');

    my $client = $t->node('client', 'e2client', $member, { version => '1.0' });
    my $fields = sub { return $DB->sqlSelectHashref('version, homeurl', 'e2client', "e2client_id=$client") };
    my %new = (version => '1.1', homeurl => 'https://example.com/');
    $t->refused(\@not_theirs, "/api/e2clients/$client", \%new, { guest => 401 });
    ok(!$as_admin->("/api/e2clients/$client", $_)->{success}, 'refused: a bad ' . join ' ', keys %$_) for { title => ' ' }, { homeurl => 'javascript:x' }, { version => 'x' x 256 }, {};
    is($fields->()->{version}, '1.0', 'the client is as it was');
    is($as_admin->("/api/e2clients/$client", \%new)->{success}, 1, 'an admin edits it');
    is_deeply($fields->(), \%new, '... which is saved');

    my $podcast = $t->node('podcast', 'podcast');
    my $title = substr 'rec ' . $t->stamp, 0, 64;
    $t->refused(\@not_theirs, '/api/recordings', { title => $title, appears_in => $podcast }, { guest => 401 });
    ok(!$as_admin->('/api/recordings', { title => $title, appears_in => $doc })->{success}, 'a recording is for a podcast');
    ok(!$as_admin->('/api/recordings', { title => '', appears_in => $podcast })->{success}, '... and has a title');
    my $recording = $as_admin->('/api/recordings', { title => $title, appears_in => $podcast })->{node_id};
    ok($recording, 'an admin adds one') or return;
    $t->adopt($recording);
    is($t->field('appears_in', 'recording', "recording_id=$recording"), $podcast, '... to that podcast');
    my $e2node = $t->node('read aloud', 'e2node');
    my $writeup = $t->writeup($e2node, $member);
    my %about = (link => 'https://example.com/a.mp3', read_by_name => $t->title($owner), writeup_author => $t->title($member), writeup_title => $t->title($e2node));
    $t->refused(\@not_theirs, "/api/recordings/$recording", \%about, { guest => 401 });
    ok(!$as_admin->("/api/recordings/$recording", { %about, %$_ })->{success}, 'refused: a wrong ' . join ' ', keys %$_) for { link => 'javascript:x' }, { read_by_name => "nobody $$" }, { writeup_author => $t->title($outsider) };
    is($t->field('read_by', 'recording', "recording_id=$recording"), 0, 'nothing was saved');
    is($as_admin->("/api/recordings/$recording", \%about)->{success}, 1, 'an admin says what it is');
    is_deeply($DB->sqlSelectHashref('link, read_by, recording_of', 'recording', "recording_id=$recording"), { link => $about{link}, read_by => $owner, recording_of => $writeup }, '... which is saved');
};

subtest 'node parameters and types' => sub {
    my $node = $t->node('parameters', 'e2node');
    my @below_admin = (guest => undef, member => $member, editor => $t->editor);
    my $set_to = sub { my ($value) = @_; return $t->count('nodeparam', "node_id=$node AND paramkey='prevent_nuke' AND paramvalue='$value'") };
    my %set = (node_id => $node, param_name => 'prevent_nuke', param_value => 1);
    $t->at_end(sub { $DB->sqlDelete('nodeparam', "node_id=$node") });
    $t->refused(\@below_admin, "/api/node_parameter/$_", \%set) for qw(set delete);
    ok(!$as_admin->('/api/node_parameter/set', { %set, param_name => 'usergroup_owner' })->{success}, "an e2node has no usergroup's parameters");
    is($t->count('nodeparam', "node_id=$node"), 0, 'nothing was set');
    is($as_admin->('/api/node_parameter/set', \%set)->{success}, 1, 'an admin sets one');
    is($set_to->(1), 1, '... which is saved');
    is($as_admin->("/api/nodes/$node/action/delete", {})->{success}, 0, '... and holds: the node is not to be deleted');
    is($t->count('node', "node_id=$node"), 1, '... so it is there');
    is($as_admin->('/api/node_parameter/delete', \%set)->{success}, 1, 'an admin removes it');
    is($set_to->(1), 0, '... for good');

    my $type = sub { return $t->field('type_nodetype', 'node', "node_id=$node") };
    my ($e2node, $document) = map { $DB->getType($_)->{node_id} } qw(e2node document);
    $t->refused(\@below_admin, '/api/nodetype_changer/change', { change_id => $node, new_nodetype => $document });
    ok(!$as_admin->('/api/nodetype_changer/change', { change_id => $node, new_nodetype => $_ })->{success}, "$_ is no type") for $member, 'document', 0;
    is($type->(), $e2node, 'it is still an e2node');
    is($as_admin->('/api/nodetype_changer/change', { change_id => $node, new_nodetype => $document })->{success}, 1, 'an admin makes it a document');
    is($type->(), $document, '... which is saved');
    is($t->fresh($node)->{type}{title}, 'document', '... and it loads as one');
};

done_testing();
