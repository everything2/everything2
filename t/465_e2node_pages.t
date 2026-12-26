#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 465_e2node_pages.t
#
# An e2node's page for the people who might open it, what it is given besides the
# writeups (drafts, categories, somewhere else to go), and its two XML views.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use XML::Parser;
use Everything;
use PageTest;

my $t = PageTest->new('e2node') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;

my $writer = $t->someone(writer => $t->member());
my $member = $t->id_of('member');
my $EVERYONE = 'guest member writer editor admin';

my $filled  = $t->node('cats & <dogs>', 'e2node', $writer, { createdby_user => $writer });
my $story   = $t->writeup($filled, $writer, doctext => 'All about cats');
my $empty   = $t->node('nothing here', 'e2node', $writer, { createdby_user => $writer });
$DB->sqlUpdate('node', { reputation => 7, totalvotes => 9 }, "node_id=$story");
$t->fresh($story);

subtest 'the page' => sub {
    is($t->who_gets($_, 'display', 'e2node'), $EVERYONE, $t->title($_) . ': everyone can read it') for $filled, $empty;
    for my $name (qw(guest member writer editor)) {
        $t->sends($name => $filled, 'display', { 'e2node.node_id' => $filled, 'e2node.title' => $t->title($filled), 'e2node.createdby.title' => $t->title($writer), 'e2node.locked' => 0,
            'e2node.group.#' => 1, 'e2node.group.0.node_id' => $story, 'e2node.group.0.author.title' => $t->title($writer), 'e2node.group.0.doctext' => 'All about cats',
            'user.is_guest' => $name eq 'guest' ? 1 : 0, 'user.is_editor' => $name eq 'editor' ? 1 : 0, start_with_tools_modal_open => '(not sent)' }, "$name: the writeup, who wrote it, and who is reading");
    }
    ok($t->data(editor => $filled, 'edit')->{start_with_tools_modal_open}, "an editor's edit view opens with the tools");
    is($t->page_data($_ => $filled, 'edit')->{type}, 'permission_denied', "a $_ has none") for qw(guest member);

    $DB->sqlInsert('nodelock', { nodelock_node => $empty, nodelock_user => $t->editor, nodelock_reason => 'Too many already' });
    $t->at_end(sub { $DB->sqlDelete('nodelock', "nodelock_node=$empty") });
    $t->sends(member => $empty, 'display', { 'e2node.locked' => 1, 'e2node.lock_reason' => 'Too many already', 'e2node.lock_user_title' => $t->title($t->editor) }, 'a locked one says why, and who locked it');
};

subtest 'the categories it is in' => sub {
    my $link = $DB->getNode('category', 'linktype')->{node_id};
    my $cat  = $t->node('category', 'category', $writer);
    $DB->sqlInsert('links', { from_node => $cat, to_node => $_->[0], linktype => $link, food => $_->[1] }) for [ $empty, 10 ], [ $filled, 20 ];
    $t->sends(guest => $filled, 'display', { 'categories.#' => 1, 'categories.0.node_id' => $cat, 'categories.0.title' => $t->title($cat), 'categories.0.position' => 2, 'categories.0.total' => 2,
        'categories.0.prev_node.node_id' => $empty, 'categories.0.next_node' => undef }, 'with its place in each, and its neighbours');
};

subtest 'drafts' => sub {
    my %status = map { $_ => $DB->getNode($_, 'publication_status')->{node_id} } qw(private public);
    my $parent = $DB->getNode('parent_node', 'linktype')->{node_id};
    my $draft = sub {
        my ($title, $author, $status) = @_;
        my $id = $t->node($title, 'draft', $author, { doctext => "Draft: $title", publication_status => $status{$status} });
        $DB->sqlInsert('links', { from_node => $id, to_node => $filled, linktype => $parent });
        return $id;
    };
    # The writer's own draft has the e2node's title, so it is the one their editor continues
    my $own    = $draft->('cats & <dogs>', $writer, 'private');
    my $shown  = $draft->('open draft', $writer, 'public');
    my $hidden = $draft->('secret draft', $writer, 'private');

    $t->sends(writer => $filled, 'display', { 'existing_draft.node_id' => $own, 'existing_draft.doctext' => 'Draft: cats & <dogs>' }, 'the writer goes on with theirs');
    is_deeply([ sort map { $_->{node_id} } @{ $t->data(writer => $filled)->{attached_drafts} } ], [ sort $shown, $hidden ], 'and sees their others for this e2node, but not that one twice');
    $t->sends(member => $filled, 'display', { existing_draft => '(not sent)', 'attached_drafts.#' => 1, 'attached_drafts.0.node_id' => $shown, 'attached_drafts.0.title' => $t->title($shown),
        'attached_drafts.0.status' => 'public', 'attached_drafts.0.author.title' => $t->title($writer) }, 'someone else sees the ones that are open to them');
    $t->sends(guest => $filled, 'display', { existing_draft => '(not sent)', attached_drafts => '(not sent)' }, 'a guest sees none');
};

subtest 'its writeups are the ones that are published' => sub {
    my $private = $DB->getNode('private', 'publication_status')->{node_id};
    my $only    = $t->node('one entry', 'e2node', $writer, { createdby_user => $writer });
    for my $e2node ($filled, $only) {
        my $entry = $t->node("entry in $e2node", 'draft', $writer, { doctext => 'Back to the drawing board', publication_status => $private });
        $DB->insertIntoNodegroup($DB->getNodeById($e2node, 'force'), -1, $entry);
        $t->at_end(sub { $DB->sqlDelete('nodegroup', "nodegroup_id=$e2node AND node_id=$entry") });
        $t->fresh($e2node);
    }
    for my $name (qw(guest member writer editor)) {
        $t->sends($name => $filled, 'display', { 'e2node.group.#' => 1, 'e2node.group.0.node_id' => $story }, "$name: the one writeup");
        $t->sends($name => $only, 'display', { 'e2node.group' => '(not sent)' }, "$name: none yet");
    }
    my $node = $t->APP->node_by_id($only);
    is($node->metadescription, $t->APP->node_by_id($empty)->metadescription, 'described like any other that is empty');
    is($node->publishtime, undef, 'with no date');
    is($t->APP->node_by_id($story)->single_writeup_display($t->APP->node_by_id($member))->{parent}{writeup_count}, 1, 'and the writeup counts one');
};

subtest 'a guest who finds nothing written is offered something to read' => sub {
    my $stash = $DB->stashData('bestrecentnodes');
    plan skip_all => 'nothing recent to offer here' unless ref $stash eq 'ARRAY' && @$stash;
    my $offered = $t->data(guest => $empty)->{best_entries};
    ok(@$offered > 0 && @$offered <= 10, 'up to ten') or diag explain $offered;
    my %known = map { $_->{writeup_id} => $_ } @$stash;
    my $entry = $offered->[0];
    is_deeply([ $entry->{title}, $entry->{author}{title}, $entry->{node_id} ], [ @{ $known{ $entry->{writeup_id} } }{qw(parent_title author_name parent_e2node)} ], 'each with its title, author and place');
    $t->sends(@$_, 'display', { best_entries => '(not sent)' }, "not to a $_->[0]" . ($_->[1] == $filled ? ' who found a writeup' : '')) for [ member => $empty ], [ guest => $filled ];
};

# ---- XML --------------------------------------------------------------------

# Every element's text by tag, with its attributes; undef if the XML is broken
sub elements {
    my ($xml) = @_;
    my (@all, @open);
    my $ok = eval {
        XML::Parser->new(Handlers => {
            Start => sub { my ($p, $tag, %attr) = @_; push @open, { %attr, tag => $tag, text => '' }; push @all, $open[-1]; },
            Char  => sub { my ($p, $text) = @_; $open[-1]{text} .= $text; },
            End   => sub { pop @open; },
        })->parse($xml);
        1;
    };
    return $ok ? \@all : undef;
}
sub text_of { my ($all, $tag) = @_; my ($first) = grep { $_->{tag} eq $tag } @{ $all || [] }; return $first && $first->{text}; }

subtest 'as xml' => sub {
    for my $as (undef, $member) {
        $t->get($as, "/node/$filled?displaytype=xml");
        my $who = $as ? 'a member' : 'a guest';
        my $all = elements($t->route->content);
        is(text_of($all, 'doctext'), 'All about cats', "$who gets the writeup");
        unlike($t->route->content, qr/<(?:reputation|totalvotes)/, 'without its votes');
    }
    $t->get(undef, "/node/$empty?displaytype=xml");
    is($t->status, 200, 'an empty one answers too');
};

subtest 'its softlinks as xml' => sub {
    my @to = @{ $DB->{dbh}->selectcol_arrayref('SELECT n.node_id FROM node n WHERE n.type_nodetype=? AND n.node_id NOT IN (?,?) AND NOT EXISTS (SELECT 1 FROM nodegroup g WHERE g.nodegroup_id=n.node_id) ORDER BY n.node_id LIMIT 68', undef,
        $DB->getType('e2node')->{node_id}, $filled, $empty) };
    plan skip_all => 'too few e2nodes here' if @to < 68;
    $DB->sqlInsert('links', { from_node => $empty, to_node => $to[$_], linktype => 0, hits => 100 + $_ }) for 0 .. $#to;
    $DB->sqlInsert('links', { from_node => $empty, to_node => $filled, linktype => 0, hits => 1000 });

    my $links = sub {
        my ($as, $id) = @_;
        $t->get($as, "/node/$id?displaytype=softlinks");
        my $all = elements($t->route->content) or return;
        is(text_of($all, 'title'), $t->title($id), 'the e2node is named');
        return [ grep { $_->{tag} eq 'e2link' } @$all ];
    };
    my %most = (guest => 24, member => 48, editor => 64);
    is(scalar @{ $links->($t->id_of($_), $empty) }, $most{$_}, "a $_ gets the $most{$_} strongest") for sort keys %most;
    my $seen = $links->($member, $empty);
    my %first = (node_id => $filled, weight => 1000, filled => 1, text => $t->title($filled));
    is_deeply({ map { $_ => $seen->[0]{$_} } keys %first }, \%first, 'strongest first, its name intact, marked as having something in it');
    is_deeply([ @{ $seen->[1] }{qw(node_id weight filled)} ], [ $to[-1], 167, 0 ], 'then the next, marked as empty');

    my $without = $t->member(vars => { noSoftLinks => 1 });
    is_deeply($links->($without, $empty), [], 'none for someone who has turned them off');
    is_deeply($links->($member, $filled), [], 'nor from an e2node that has none');
};

$t->nobody_visited;
done_testing();
