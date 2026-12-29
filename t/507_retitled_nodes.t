#!/usr/bin/perl -w
#
# A node that's retitled is found by the words of its new title, however that happens, and not by the old ones (#5084).
#
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Search;
use TestSeed;

initEverything 'everything';
my $DB   = $Everything::DB;
my $APP  = $Everything::APP;
my $root = $DB->getNode('root', 'user');

my @made;
END {
    for my $id (reverse @made) { my $node = $DB->getNodeById($id, 'force') or next; $DB->nukeNode($node, -1, 1) }
    TestSeed::cleanup($DB) if $DB;
}

sub word { return join q{}, map { ('b', 'd', 'g', 'k', 'l', 'm', 'r', 't')[rand 8] . ('a', 'o', 'u')[rand 3] } 1 .. 7 }
sub found { my ($word) = @_; return join ' ', sort { $a <=> $b } map { $_->{node_id} } @{ Everything::Search->titles($word) } }
sub indexed { my ($id) = @_; return $DB->{dbh}->selectcol_arrayref("SELECT word FROM searchwords WHERE node_id=$id ORDER BY word") }
sub add {
    my ($title, $type, $author) = @_;
    my $id = $DB->insertNode($title, $type || 'e2node', $author || $root, {}, 1) or die "not made: $title";
    push @made, $id;
    return $id;
}

subtest 'a new title' => sub {
    my ($old, $kept, $new) = (word(), word(), word());
    my $id = add("$old $kept");
    my $node = $DB->getNodeById($id);
    $node->{title} = "$kept and $new";
    ok($DB->updateNode($node, -1), 'updated');
    is(found($new), $id, 'found by the new word');
    is(found($kept), $id, '...and the one that stays');
    is(found($old), '', '...and not by the old one');
    is_deeply(indexed($id), [ sort 'and', $kept, $new ], 'each word is there once');

    my $before = $DB->{dbh}->selectcol_arrayref("SELECT id FROM searchwords WHERE node_id=$id ORDER BY id");
    $node->{title} = "\u$kept, and $new!";
    $DB->updateNode($node, -1);
    is_deeply($DB->{dbh}->selectcol_arrayref("SELECT id FROM searchwords WHERE node_id=$id ORDER BY id"), $before,
        'capitals and punctuation change nothing');

    $DB->nukeNode($DB->getNodeById($id), -1);
    is_deeply(indexed($id), [], 'none are left when it is deleted');
    ok($DB->resurrectNode($id), 'brought back');
    is_deeply(indexed($id), [ sort 'and', $kept, $new ], '...with the words of its title');
};

subtest 'two words that differ by an accent' => sub {
    my $word = word();
    utf8::upgrade(my $accented = "$word\x{e9}e");
    my $id = add("$accented and ${word}ee");
    my $node = $DB->getNodeById($id);
    $node->{title} = $accented;
    $DB->updateNode($node, -1);
    is_deeply(indexed($id), [ $accented ], 'only the one that was taken out goes');
};

subtest 'publishing a draft, and taking it back' => sub {
    my $author = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'author')->{node_id});
    my ($draft_word, $e2node_word) = (word(), word());
    my $e2node = add($e2node_word);
    my $id     = add($draft_word, 'draft', $author->NODEDATA);
    my $published = $APP->node_by_id($id)->_become_writeup($APP->node_by_id($e2node), $APP->node_by_name('idea', 'writeuptype'), {});
    ok($published->{writeup}, 'published') or diag explain $published;
    is(found($draft_word), '', "not found by the draft's title");
    is(found($e2node_word), $e2node, "...and by its e2node's only the e2node is");

    ok($published->{writeup}->_become_draft({ status => 'private', title => $draft_word }), 'and a draft again');
    is(found($draft_word), $id, 'found by its own title');
    is(found($e2node_word), $e2node, "...and not by the e2node's");
};

subtest 'what a search never lists' => sub {
    my $word = word();
    for my $type (qw(writeup debatecomment)) {
        my $id = add("$word $type", $type);
        is_deeply(indexed($id), [], "a $type isn't there");
        my $node = $DB->getNodeById($id);
        $node->{title} = "$word again";
        $DB->updateNode($node, -1);
        is_deeply(indexed($id), [], '...nor with a new title');
        $DB->nukeNode($DB->getNodeById($id), -1);
        ok($DB->resurrectNode($id), '...nor when it is brought back');
        is_deeply(indexed($id), [], '...from the dead');
    }
    is(found($word), '', 'so nothing is found');
};

subtest 'the job for the ones before' => sub {
    ok(do("$FindBin::Bin/../tools/jobs/repair_title_search.pl"), 'loads') or diag $@ || $!;
    my ($old, $new, $right) = (word(), word(), word());
    my $id = add("$old kakadu");
    utf8::upgrade(my $accented = "$right caf\x{e9}");
    my $fine = add($accented);
    $DB->sqlUpdate('node', { title => "$new kakadu" }, "node_id=$id");
    my $gone = 2_100_000_000 + int rand 1_000_000;    # further than any node's id
    Everything::Search->add_title($gone, $old);
    my $writeup = add("$right writeup", 'writeup');
    Everything::Search->add_title($writeup, $right);
    my $draft = add("$right draft", 'draft');
    Everything::Search->remove_title($draft, 'draft');

    my $run = sub {
        my ($apply) = @_;
        local $ENV{E2_APPLY} = $apply;
        open(my $quiet, '>', \my $said) or die;
        my $stdout = select $quiet;
        my %count;    # ours only: the tests running beside this one retitle nodes too
        for my $one ($id, $fine, $gone, $writeup, $draft)
        {
            my $count = main::run($one, $one);
            $count{$_} += $count->{$_} for grep { $_ ne 'nodes' } keys %$count;
        }
        select $stdout;
        return \%count;
    };
    my $wrong = { retitled => 1, missing => 1, wrong => 1, gone => 1, unlisted => 1 };
    is_deeply($run->(0), $wrong, 'a dry run says what is wrong');
    is(found($old), $id, '...and changes nothing');
    is_deeply($run->(1), $wrong, 'a real one says the same');
    is(found($new), $id, '...and the node is found by its title');
    is(found($old), '', "...and not by what it was");
    is_deeply(indexed($writeup), [], "a writeup isn't there any more");
    is_deeply(indexed($draft), [$right], "a draft's words stay as they are");
    is_deeply($run->(1), { map { $_ => 0 } keys %$wrong }, 'the next one finds nothing');
};

done_testing();
