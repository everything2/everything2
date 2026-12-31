#!/usr/bin/perl -w
#
# Searching for titles (Everything::Search), and the page that lists what's found: what each reader sees on it, what
# "Near Matches" adds (#5083), and that a longer list doesn't take more queries (#5082).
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
use MockRequest;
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

my $member = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'searcher')->{node_id});
my $guest  = $APP->node_by_id($Everything::CONF->guest_user);

# A word that's only this run's. Vowels in between, so that trimming leaves it alone.
sub word { return join q{}, map { ('b', 'd', 'g', 'k', 'l', 'm', 'r', 't')[rand 8] . ('a', 'o', 'u')[rand 3] } 1 .. 7 }
my $word = word();

sub add {
    my ($title, $type) = @_;
    my $id = $DB->insertNode($title, $type || 'e2node', $root, {}, 1) or die "not made: $title";
    push @made, $id;
    return $id;
}

sub add_with_writeup {
    my ($title, @texts) = @_;
    my $e2node = add($title);
    my $rank = 0;
    foreach my $text (@texts) {
        my $id = add("$title (idea $rank)", 'writeup');
        $DB->sqlUpdate('document', { doctext => $text }, "document_id=$id");
        $DB->sqlUpdate('node', { reputation => 10 * $rank }, "node_id=$id");
        $DB->sqlInsert('nodegroup', { nodegroup_id => $e2node, nodegroup_rank => $rank, node_id => $id, orderby => $rank });
        $rank++;
    }
    return $e2node;
}

sub ids { return [ map { $_->{node_id} } @_ ] }

subtest 'titles' => sub {
    my $both = add("$word dakota lobuma");
    my $one  = add("$word alone");
    my $found = Everything::Search->titles("$word lobuma");
    is_deeply(ids(@$found), [ $both, $one ], 'the one with the most of the words is first');
    is($found->[0]{title}, "$word dakota lobuma", 'with its row');
    is($found->[0]{type}{title}, 'e2node', '...and its type');

    is_deeply(Everything::Search->titles($_), [], "nothing for '$_'") foreach '', '0', 'a', 'the and', '!?', 'writeup';
    is_deeply(Everything::Search->titles(undef), [], '...or no words at all');
    is_deeply(ids(@{ Everything::Search->titles("\U$word\E! alone's") }), ids(@{ Everything::Search->titles("$word alones") }),
        "capitals and punctuation don't matter");

    $DB->sqlInsert('searchwords', { word => $word, node_id => 2_000_000_001, soundex_value => 'X' });
    is(scalar @{ Everything::Search->titles($word) }, 2, "words that are left of a node that's gone find nothing");
    Everything::Search->remove_title(2_000_000_001, $word);
};

subtest 'adding and removing one' => sub {
    my $id = add("$word twice $word");
    my $indexed = sub { return $DB->{dbh}->selectcol_arrayref("SELECT word FROM searchwords WHERE node_id=$id ORDER BY word") };
    is_deeply($indexed->(), [ sort 'twice', $word ], 'a new node has each of its words once');
    $DB->nukeNode($DB->getNodeById($id), -1, 1);
    is_deeply($indexed->(), [], "a deleted one hasn't any");
};

my $page = $APP->node_by_name('Findings:', 'superdoc') && do {
    require Everything::Page::findings;
    Everything::Page::findings->new;
};
ok($page, 'the page');

sub listed {
    my ($user, %param) = @_;
    return $page->buildReactData(MockRequest->new(user => $user, query_params => { searchy => 1, %param }));
}

subtest 'a guest who only opens an address' => sub {
    my $w = word();
    add_with_writeup("$w one", 'Something.');
    my $asked = 0;
    my $data = do {
        my $titles = \&Everything::Search::titles;
        no warnings 'redefine';
        local *Everything::Search::titles = sub { $asked++; goto &$titles };
        listed($guest, node => $w, searchy => undef);
    };
    is($asked, 0, 'nothing is searched for yet');
    is_deeply($data, { type => 'findings', search_term => $w, search_was_node_id => 0, lastnode_id => 0, ask_for_results => 1 }, '...and the page is told to ask');
    is(scalar @{ listed($guest, node => $w)->{findings} }, 1, 'then it is');
    is(scalar @{ listed($guest, node => $w, searchy => undef, $_ => 1)->{findings} // [] }, 1, "and with $_") foreach qw(soundex match_all);
    is(scalar @{ listed($member, node => $w, searchy => undef)->{findings} }, 1, 'a member has the results at once');
};

subtest 'who sees what' => sub {
    my $w      = word();
    my $full   = add_with_writeup("$w full", 'The first.', '<p>The <b>best</b> one,</p><p>with a [link|pipe link].</p>');
    my $empty  = add("$w empty");
    my $draft  = add("$w draft", 'draft');
    $DB->sqlUpdate('draft', { publication_status => $DB->getNode('private', 'publication_status')->{node_id} }, "draft_id=$draft");
    my $unwanted = add_with_writeup("$w heroin", 'Fine.');

    my $for_guest = listed($guest, node => $w);
    is_deeply(ids(@{ $for_guest->{findings} }), [$full], 'a guest: neither the empty e2node, the draft nor the one ads mind');
    is($for_guest->{findings}[0]{excerpt}, 'The best one, with a pipe link.', '...with a piece of the best writeup');
    is($for_guest->{findings}[0]{writeup_count}, 2, '...and how many there are');
    ok($for_guest->{has_excerpts}, '...which the page is told');

    my $for_member = listed($member, node => $w);
    is_deeply([ sort @{ ids(@{ $for_member->{findings} }) } ], [ sort $full, $empty, $unwanted ], 'a member: all but the private draft');
    is_deeply(ids(grep { $_->{is_nodeshell} } @{ $for_member->{findings} }), [$empty], '...with the empty one marked');
    ok(!(grep { exists $_->{excerpt} } @{ $for_member->{findings} }), '...and no excerpts');
    ok(!$for_member->{has_excerpts}, '...which the page is told');

    is_deeply(ids(@{ listed($guest, node => "$w heroin")->{findings} }), [ $unwanted, $full ], 'a guest who asks for that word gets it');
    my $only = word();
    my $last = add_with_writeup("$only heroin", 'All there is about heroin.');
    my $found = listed($guest, node => $only)->{findings};
    is_deeply(ids(@$found), [$last], '...as does one who would otherwise get nothing');
    is($found->[0]{excerpt}, 'All there is about heroin.', '...with its excerpt');
};

subtest 'excerpts, and how many queries they take' => sub {
    my $queries = sub {
        my ($do) = @_;
        my $count = sub { return ($DB->{dbh}->selectrow_array("SHOW SESSION STATUS LIKE 'Questions'"))[1] };
        my $before = $count->();
        $do->();
        return $count->() - $before - 1;
    };

    my $two = word();
    add_with_writeup("$two number $_", "Number $_.") foreach 1 .. 2;
    listed($guest, node => $two);    # whatever is only loaded once
    my $for_two = $queries->(sub { listed($guest, node => $two) });
    cmp_ok($for_two, '<=', 5, "$for_two queries for two titles");

    my $w = word();
    my %text = (4 => 'This is about heroin.', 7 => '', 8 => 'And so is heroin.');
    add_with_writeup("$w number $_", $text{$_} // "Number $_.") foreach 1 .. 13;
    my @findings;
    my $for_all = $queries->(sub { @findings = @{ listed($guest, node => $w)->{findings} } });
    is(scalar @findings, 13, 'thirteen titles are all listed');
    is(scalar(grep { $_->{excerpt} } @findings), 10, '...ten of them with an excerpt');
    ok(!(grep { ($_->{excerpt} // '') =~ /heroin/ } @findings), "...and none that ads mind");
    is($for_all, $for_two + 1, '...and that takes one query more, for the excerpts after the first ten');

    # Accounts, documents and drafts aren't loaded to find out who may see them
    add("$two $_", 'document') foreach 1 .. 5;
    add("$two draft $_", 'draft') foreach 1 .. 5;
    $DB->getCache->flushCache;
    listed($guest, node => $two);
    $DB->getCache->removeNode($_) foreach grep { $_ } map { $DB->getCache->getCachedNodeById($_) } @made[-10 .. -1];
    my $listed;
    my $mixed = $queries->(sub { $listed = listed($guest, node => $two)->{findings} });
    is(scalar(@$listed), 7, 'documents are listed too, and drafts are not');
    is($mixed, $for_two, '...for no more queries');
};

subtest 'Near Matches' => sub {
    # Not a word that hundreds of titles sound like: only so many are listed
    my $w;
    do { $w = word() } while $DB->{dbh}->selectrow_array('SELECT COUNT(*) FROM searchwords WHERE soundex_value = LEFT(SOUNDEX(?), 10)', undef, $w) > 50;
    my $near = $w =~ s/a$|o$|u$/uh/r;    # another word, and it sounds the same
    my $exact = add("$w here");
    my $like  = add("$near there");
    is_deeply(ids(@{ listed($member, node => $w)->{findings} }), [$exact], 'only the word itself, without it');
    my @with = @{ ids(@{ listed($member, node => $w, soundex => 1)->{findings} }) };
    is($with[0], $exact, 'with it, the word itself is first');
    ok((grep { $_ == $like } @with), '...and one that sounds like it is listed too') or diag("for $w");
};

done_testing();
