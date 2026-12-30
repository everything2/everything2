#!/usr/bin/perl -w
#
# What every insert, save or delete of an e2node, writeup, draft or node forward does, whoever asks for it:
# on_insert, on_save and on_delete in their classes, which NodeBase calls.
#
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use WriteTest;

my $t = WriteTest->new('saving') or plan skip_all => 'app.psgi unavailable';
my ($APP, $DB) = ($t->APP, $t->DB);

my $editors = $DB->getNode('Content Editors', 'usergroup')->{node_id};
my ($author, $other) = map { $t->member } 1 .. 2;

# Someone makes the request, or nobody does, as in a job
sub as {
    my ($who, $do) = @_;
    local $Everything::HTML::USER = $who ? $t->fresh($who) : '';
    return $do->();
}
sub insert {
    my ($who, $title, $type, $data) = @_;
    my $id = as($who, sub { $DB->insertNode($title, $type, $DB->getNodeById($who || $t->root), $data) });
    return $t->adopt($id);
}
sub save {
    my ($who, $id, %change) = @_;
    my $node = $t->fresh($id);
    return as($who, sub { $DB->updateNode({ %$node, %change }, -1) });
}
sub row { my ($table, $id) = @_; return $DB->sqlSelectHashref('*', $table, "${table}_id=" . int $id) }
sub status_of { my ($id) = @_; return $DB->getNodeById(row(draft => $id)->{publication_status})->{title} }
my $name = $t->stamp;

subtest 'an e2node belongs to the editors' => sub {
    my $id = insert($author, "$name e2node", 'e2node');
    is($t->field('author_user', 'node', "node_id=$id"), $editors, 'from the start');
    is(row(e2node => $id)->{createdby_user}, $author, 'and says who made it');

    save($other, $id, author_user => $other);
    is($t->field('author_user', 'node', "node_id=$id"), $editors, 'given to someone, it goes back');
    is(row(e2node => $id)->{createdby_user}, $other, '... with their name on it');

    my $untouched = $t->node('left alone', 'e2node', $author);
    is($t->field('author_user', 'node', "node_id=$untouched"), $author, 'unless maintenance is skipped');
};

subtest 'its group is put right' => sub {
    my $e2node = insert($author, "$name group", 'e2node');
    my $writeup = $t->writeup($e2node, $author);
    my $stray = $t->node('not a writeup', 'document');
    $DB->insertIntoNodegroup($DB->getNodeById($e2node, 'force'), -1, $stray);
    $DB->sqlUpdate('node', { title => 'something else' }, "node_id=$writeup");
    $t->fresh($writeup);

    save(undef, $e2node, title => "$name regrouped");
    is_deeply([ map { $_ } @{ $t->fresh($e2node)->{group} } ], [$writeup], 'only writeups are in it');
    is($t->title($writeup), "$name regrouped (thing)", 'which are named after it');
};

subtest 'a draft has a status and a title of its own' => sub {
    my $first = insert($author, "$name draft", 'draft');
    is(status_of($first), 'private', 'a new one is private');
    my $shared = $DB->getNode('shared', 'publication_status')->{node_id};
    is(status_of(insert($author, "$name shared", 'draft', { publication_status => $shared })), 'shared', 'or what was asked for');

    my ($second, $third) = map { insert($author, "$name draft", 'draft', { doctext => "copy $_" }) } 1 .. 2;
    is_deeply([ map { $t->title($_) } $first, $second, $third ], [ "$name draft", "$name draft (1)", "$name draft (2)" ], 'the next of that name are numbered');
    is($t->title(insert($other, "$name draft", 'draft', { doctext => 'mine' })), "$name draft", 'someone else can have one');
    like($t->title(insert($author, ' [] ', 'draft', { doctext => 'nameless' })), qr/\Auntitled draft(?: \(\d+\))?\z/, 'one without a name is given one');

    save($author, $second, title => "$name draft");
    is($t->title($second), "$name draft (1)", 'nor can it be renamed to one they have');
    save($author, $second, doctext => 'more');
    is($t->title($second), "$name draft (1)", 'it keeps its number');
};

subtest 'saving a writeup' => sub {
    my $e2node = insert($author, "$name taken", 'e2node');
    my $draft = insert($author, "$name taken", 'draft', { doctext => 'before' });
    my $theirs = insert($other, "$name taken", 'draft', { doctext => 'before' });
    is($t->title($draft), "$name taken", 'a draft may be named after an e2node');

    my $writeup = $t->writeup($e2node, $author);
    my $version = sub { return $t->field('version', 'version', "version_id=$e2node") || 0 };
    my $was = $version->();
    save($other, $writeup, doctext => 'one');
    is($t->title($draft), "$name taken", 'when it is someone else who saves it, their drafts are left alone');
    cmp_ok($version->(), '>', $was, 'but everyone sees the e2node afresh');
    save($author, $writeup, doctext => 'two');
    is($t->title($draft), "$name taken (1)", 'its author can not have a draft of that name as well');
    is($t->title($theirs), "$name taken", '... others can');
};

subtest 'deleting a draft' => sub {
    my ($old_author, $new_author) = (1, $author);    # 1 is from before October 2008, whatever it is
    my %kept = (upvotes => 3, cools => 4);
    $DB->sqlDelete('xpHistoryCache', "xpHistoryCache_id=$_") foreach $old_author, $new_author;
    $DB->sqlInsert('xpHistoryCache', { xpHistoryCache_id => $_, %kept }) foreach $old_author, $new_author;
    $t->at_end(sub { $DB->sqlDelete('xpHistoryCache', "xpHistoryCache_id=$_") foreach $old_author, $new_author });

    foreach my $case ([ $old_author, 2, { upvotes => 6, cools => 5 }, 'their old XP counts them' ], [ $old_author, 9, { upvotes => 15, cools => 6 }, '... or its reputation, if votes were lost' ],
        [ $new_author, 2, \%kept, 'unless they joined later' ]) {
        my ($by, $reputation, $xp, $what) = @$case;
        my $id = $t->node("voted on $what", 'draft', $by, { reputation => $reputation });
        $DB->sqlUpdate('node', { reputation => $reputation }, "node_id=$id");
        $DB->sqlInsert('vote', { vote_id => $id, voter_user => $_, weight => 1 }) foreach 1 .. 4;
        $DB->sqlInsert('coolwriteups', { coolwriteups_id => $id, cooledby_user => $other });
        as($by == $author ? $author : $t->root, sub { $DB->nukeNode($t->fresh($id), -1) });
        is($t->count('vote', "vote_id=$id") + $t->count('coolwriteups', "coolwriteups_id=$id"), 0, 'its votes and C!s go with it');
        my $now = row(xpHistoryCache => $by);
        is_deeply({ map { $_ => $now->{$_} } keys %kept }, $xp, $what);
    }
};

subtest 'deleting a writeup or an e2node' => sub {
    my $e2node = insert($author, "$name going", 'e2node');
    my @writeups = map { $t->writeup($e2node, $_) } $author, $other, $author;
    as($t->root, sub { $DB->nukeNode($t->fresh($writeups[2]), -1) });
    ok(!$t->fresh($writeups[2]), 'the writeup is gone');
    is($t->logged("%$name going%was removed%"), 1, '... and the security log has it');

    as($t->root, sub { $DB->nukeNode($t->fresh($e2node), -1) });
    ok(!$t->fresh($e2node), 'so is the e2node');
    foreach my $id (@writeups[ 0, 1 ]) {
        is($t->fresh($id)->{type}{title}, 'draft', 'its writeups are drafts');
        is(status_of($id), 'removed', '... removed ones');
        is($t->title($id), "$name going", '... with its title');
    }

    my $kept = insert($author, "$name orphans", 'e2node');
    my $writeup = $t->writeup($kept, $author);
    as(undef, sub { $DB->nukeNode($t->fresh($kept), -1) });
    is($t->fresh($writeup)->{type}{title}, 'writeup', 'with nobody asking, they are left');
};

subtest 'a node forward points to an e2node' => sub {
    my $e2node = insert($author, "$name target", 'e2node');
    my $forward = insert($t->root, "$name forward", 'node_forward', { doctext => "$name target" });
    is($t->field('doctext', 'document', "document_id=$forward"), $e2node, 'by its id, when given its title');
    save($t->root, $forward, doctext => "no such $name");
    is($t->field('doctext', 'document', "document_id=$forward"), "no such $name", 'a title that is not there stays');
    save($t->root, $forward, doctext => 12);
    is($t->field('doctext', 'document', "document_id=$forward"), 12, 'and so does an id');
};

$t->nobody_visited;
done_testing();
