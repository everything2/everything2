#!/usr/bin/perl -w
#
# The draft editor's autosave and version restore must reach every worker's cached copy of the
# draft: a worker that still has the older text serves it to the author, and the next save from
# there can put it back over the newer text. Each case has a second worker holding the draft in
# its cache, saves through the API on this worker, then checks what the second one serves next.
#
# An autosave changes the text and nothing else.
#
# "Another worker" is a second NodeBase with its own cache.
#
use strict;
use warnings;
use utf8;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use JSON;
use Everything;
use Everything::API::autosave;
use Everything::API::drafts;
use TestSeed;

binmode Test::More->builder->$_, ':encoding(UTF-8)' for qw(output failure_output todo_output);

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;

{
    package AutosaveRequest;
    sub new            { my ($c, $user, $data) = @_; return bless { user => $user, data => $data }, $c }
    sub user           { $_[0]{user} }
    sub is_guest       { 0 }
    sub POSTDATA       { JSON::encode_json($_[0]{data} || {}) }
    sub JSON_POSTDATA  { $_[0]{data} }
    sub param          { return }
    sub request_method { 'POST' }
}

my @drafts;
END {
    for my $id (@drafts) {
        if (my $n = $DB->getNodeById($id, 'force')) { $DB->nukeNode($n, -1, 1) }
        $DB->sqlDelete('tomb',     "node_id=$id");
        $DB->sqlDelete('autosave', "node_id=$id");
        $DB->sqlDelete('nodenote', "nodenote_nodeid=$id");
    }
    TestSeed::cleanup($DB);
}

my $autosave = Everything::API::autosave->new;
my $writer = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'autosave')->{node_id});
my $other  = Everything::NodeBase->new;
ok($other && $other->{cache} != $DB->{cache}, 'a second worker with its own cache');

sub new_draft {
    my ($label) = @_;
    my (undef, $res) = @{ Everything::API::drafts->new->create_draft(AutosaveRequest->new($writer,
        { title => "Autosave $label $$", doctext => 'first' })) };
    my $id = $res->{draft}{node_id} or return;
    push @drafts, $id;
    return $id;
}

# Each save is a request of its own on this worker.
sub autosave {
    my ($id, $text) = @_;
    $DB->{cache}->resetCache;
    return $autosave->create(AutosaveRequest->new($writer, { node_id => $id, doctext => $text }))->[1];
}
sub restore {
    my ($version) = @_;
    $DB->{cache}->resetCache;
    return $autosave->restore_version(AutosaveRequest->new($writer), $version)->[1];
}

# What the other worker serves on its next request.
sub other_next_request { $other->{cache}->resetCache; return $other->getNodeById($_[0]) }
sub stored   { return $DB->sqlSelect('doctext', 'document', "document_id=$_[0]") }
sub versions { return $DB->{dbh}->selectall_arrayref(
    'SELECT doctext, save_type, author_user FROM autosave WHERE node_id=? ORDER BY autosave_id', {}, $_[0]) }

subtest 'an autosave' => sub {
    my $id = new_draft('text');
    ok($id, 'a draft');
    is(other_next_request($id)->{doctext}, 'first', 'the other worker has it cached');

    my $res = autosave($id, 'second – café');
    is($res->{saved}, 1, 'the editor autosaves new text');
    is(stored($id), 'second – café', 'it is stored');
    is(other_next_request($id)->{doctext}, 'second – café', "the other worker's next request has the new text");
    is($DB->getNodeById($id)->{doctext}, 'second – café', 'and so does this one');
    is_deeply(versions($id), [['first', 'auto', $writer->node_id]], 'the text before it is in the version history');

    ok(autosave($id, '')->{saved}, 'an autosave of an emptied draft');
    is(stored($id), '', 'is stored');
    is(other_next_request($id)->{doctext}, '', 'and seen by the other worker');
};

subtest 'a save on a worker that had the draft cached before the autosave' => sub {
    my $id = new_draft('overwrite');
    other_next_request($id);
    autosave($id, 'the newer text');

    # A change to something else, saved from the other worker's copy
    my $copy = other_next_request($id);
    $copy->{collaborators} = $writer->title;
    ok($other->updateNode($copy, -1, undef, 'skip maintenance'), 'the other worker saves the draft');
    is(stored($id), 'the newer text', 'the autosaved text is still there');
};

subtest 'an autosave with nothing new' => sub {
    my $id = new_draft('same');
    my $version = sub { $DB->sqlSelect('version', 'version', "version_id=$id") };
    my $before = $version->();
    my $res = autosave($id, 'first');
    is($res->{message}, 'no_changes', 'says so');
    is($res->{saved}, 0, 'saves nothing');
    is_deeply(versions($id), [], 'adds no version');
    is($version->(), $before, 'and leaves every cached copy current');
};

subtest 'an autosave changes only the text' => sub {
    my $id = new_draft('only text');
    $DB->sqlUpdate('node', { createtime => '2001-02-03 04:05:06', hits => 7 }, "node_id=$id");
    my $row = sub {
        my $r = $DB->{dbh}->selectrow_hashref('SELECT * FROM node JOIN draft ON draft_id=node_id JOIN document ON document_id=node_id WHERE node_id=?', {}, $id);
        delete @$r{qw(doctext edittime)};    # MySQL moves edittime whenever the text changes
        return $r;
    };
    my $lasttime = sub { $DB->sqlSelect('lasttime', 'user', 'user_id=' . $writer->node_id) };
    my $seen = $lasttime->();

    # This worker has the draft cached; the author asks for review on another one
    $DB->getNodeById($id);
    my $copy = $other->getNodeById($id, 'force');
    $copy->{publication_status} = $DB->getNode('review', 'publication_status')->{node_id};
    ok($other->updateNode($copy, -1, undef, 'skip maintenance'), 'another worker puts the draft in review');
    my $before = $row->();

    # Same request on this worker: its cached copy still counts as checked
    my $res = $autosave->create(AutosaveRequest->new($writer, { node_id => $id, doctext => 'changed' }))->[1];
    ok($res->{saved}, 'autosaved');
    is_deeply($row->(), $before, 'title, author, status, collaborators, hits and dates are as they were');
    is($lasttime->(), $seen, "and so is the author's last visit");
    is($DB->sqlSelect('COUNT(*)', 'nodenote', "nodenote_nodeid=$id"), 0, 'no note is added');
};

subtest 'restoring a version' => sub {
    my $id = new_draft('restore');
    my $version = autosave($id, 'second')->{autosave_id};
    ok($version, 'the first text is in the version history');
    is(other_next_request($id)->{doctext}, 'second', 'the other worker has the second');

    ok(restore($version)->{success}, 'the author restores the first');
    is(stored($id), 'first', 'it is stored');
    is(other_next_request($id)->{doctext}, 'first', "the other worker's next request has it");
    is_deeply([ map { [ @$_[0, 1] ] } @{ versions($id) } ], [['first', 'auto'], ['second', 'manual']],
        'and the text it replaced is in the history');
};

# The draft is published by another worker while this one is saving: after it has read the draft,
# before updateNode compares what it was given with the database.
subtest 'an autosave during a publish' => sub {
    my $id = new_draft('publish');
    my $writeup = $DB->getType('writeup')->{node_id};
    my $public  = 0;
    my $published;
    # NodeBases in one process share a connection (DBI caches it); another worker has its own.
    my $C = $Everything::CONF;
    my $dbh = DBI->connect('DBI:mysql:database=' . $C->database . ';host=' . $C->everything_dbserv . ';port='
        . $C->everything_dbport . ';mysql_ssl=1;mysql_get_server_pubkey=1', $C->everyuser, $C->everypass, { RaiseError => 1 });
    my $connection = sub { return $_[0]->selectrow_array('SELECT CONNECTION_ID()') };
    isnt($connection->($dbh), $connection->($DB->{dbh}), 'another connection');
    {
        no warnings 'redefine';
        my $orig = \&Everything::NodeBase::getNodeById;
        local *Everything::NodeBase::getNodeById = sub {
            if (!$published && $_[0] == $DB && ($_[2] // '') eq 'nocache' && "$_[1]" eq "$id") {
                $published = $dbh->do('UPDATE node, draft SET type_nodetype=?, title=?, publication_status=? WHERE node_id=? AND draft_id=node_id',
                    {}, $writeup, "Published $$", $public, $id);
            }
            return $orig->(@_);
        };
        ok(autosave($id, 'last words')->{saved}, 'autosaved');
    }
    ok($published, 'and published meanwhile');
    my ($type, $title, $status) = $DB->{dbh}->selectrow_array(
        'SELECT type_nodetype, title, publication_status FROM node JOIN draft ON draft_id=node_id WHERE node_id=?', {}, $id);
    is_deeply([ $type, $title, $status ], [ $writeup, "Published $$", $public ], 'it stays published');
    is(stored($id), 'last words', 'with the last text');
    $DB->sqlUpdate('node', { type_nodetype => $DB->getType('draft')->{node_id} }, "node_id=$id");    # for the cleanup
};

subtest 'a save that fails' => sub {
    my $id = new_draft('fails');
    my $res;
    {
        no warnings 'redefine';
        local *Everything::NodeBase::executeQuery = sub { die "no database\n" };
        $res = autosave($id, 'never stored');
    }
    is($res->{error}, 'update_failed', 'is reported');
    is(stored($id), 'first', 'the text is as it was');
    is($DB->getNodeById($id)->{doctext}, 'first', 'and this worker does not serve the lost text');
};

done_testing();
