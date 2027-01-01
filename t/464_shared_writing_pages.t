#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 464_shared_writing_pages.t
#
# The pages of things people write together or keep to themselves: categories,
# collaborations (with their edit lock), site documents and drafts.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use JSON;
use Everything;
use PageTest;

my $t = PageTest->new('shared') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $GONE = 2_000_000_001;    # no such node

my $owner  = $t->someone(owner  => $t->member());
my $helper = $t->someone(helper => $t->member());
my $EVERYONE = 'guest member owner helper editor admin';

# ---- Categories -------------------------------------------------------------
# Who may edit one is t/309's

subtest 'a category' => sub {
    my $link  = $DB->getNode('category', 'linktype')->{node_id};
    my $cat   = $t->node('category', 'category', $owner, { doctext => 'About [things]' });
    my @entry = ($t->node('first', 'e2node', $helper), $t->node('second', 'document', $helper), $t->node('third', 'e2node', $GONE));
    # Put in out of order; "food" is the place each was given. One has since been deleted.
    $DB->sqlInsert('links', { from_node => $cat, to_node => $_->[0], linktype => $link, food => $_->[1] }) for [ $entry[2], 30 ], [ $GONE, 25 ], [ $entry[0], 10 ], [ $entry[1], 20 ];

    is($t->who_gets($cat, 'display', 'category'), $EVERYONE, 'everyone can read it');
    is($t->who_gets($cat, 'edit', 'category_edit'), 'owner editor admin', 'its owner and editors get the form');

    my %entries = (
        'members.#'           => 3,
        'members.0.node_id'   => $entry[0],
        'members.0.title'     => $t->title($entry[0]),
        'members.0.type'      => 'e2node',
        'members.1.title'     => $t->title($entry[1]),
        'members.1.type'      => 'document',
        'members.1.author'    => $t->title($helper),
        'members.1.author_id' => $helper,
        'members.2.title'     => $t->title($entry[2]),
        'members.2.author'    => 'Unknown',
    );
    my %about = ('category.node_id' => $cat, 'category.title' => $t->title($cat), 'category.author' => $t->title($owner), 'category.author_id' => $owner, 'category.author_type' => 'user', 'category.is_public' => 0);
    $t->sends($_->[0], $cat, 'display', { %about, %entries, 'category.raw_description' => 'About [things]', 'category.member_count' => 3, can_edit => $_->[1] },
        "$_->[0]: what it is about and its entries in order, but for one that is gone" . ($_->[1] ? ', and an edit button' : '')) for [ guest => 0 ], [ member => 0 ], [ owner => 1 ], [ editor => 1 ];
    my $made = $t->data(guest => $cat)->{category}{createtime};
    ok($made =~ /\A\d+\z/ && abs($made - time) < 3600, 'with when it was made');

    $t->sends($_->[0], $cat, 'edit', { %about, %entries, 'category.description' => 'About [things]', can_edit_meta => $_->[1], can_manage_members => 1 },
        "$_->[0]: the form starts with the same" . ($_->[1] ? ', and lets them rename it or give it away' : '')) for [ owner => 0 ], [ editor => 1 ];
};

subtest 'whose category it is' => sub {
    my $group  = $t->node('keepers', 'usergroup');
    my $guest  = $Everything::CONF->guest_user;
    my %cat    = map { $_->[0] => $t->node("$_->[0] category", 'category', $_->[1]) } [ group => $group ], [ public => $guest ], [ orphan => $GONE ];
    $t->sends(guest => $cat{group}, 'display', { 'category.author' => $t->title($group), 'category.author_type' => 'usergroup', 'category.is_public' => 0, members => [], 'category.raw_description' => '' }, "a usergroup's, with nothing in it yet");
    $t->sends(guest => $cat{public}, 'display', { 'category.is_public' => 1 }, 'one anyone can add to');
    $t->sends(editor => $cat{public}, 'edit', { 'category.is_public' => 1, guest_user_id => $guest }, 'and the form knows how to make it so');
    $t->sends($_->[0], $cat{orphan}, $_->[1], { 'category.author' => 'Unknown', 'category.author_type' => '' }, "$_->[1]: one whose maintainer is gone") for [ guest => 'display' ], [ editor => 'edit' ];
};

# ---- Collaborations ---------------------------------------------------------

my %collab = map { $_->[0] => $t->node("$_->[0] collaboration", 'collaboration', $owner, { doctext => 'Our draft', public => $_->[1] }) } [ private => 0 ], [ public => 1 ];
$DB->insertIntoNodegroup($t->fresh($_), -1, [ $owner, $helper ]) for values %collab;
my $lock = sub { return $DB->sqlSelectHashref('lockedby_user, locktime', 'collaboration', "collaboration_id=$_[0]") };

subtest 'a collaboration' => sub {
    is($t->who_gets($collab{private}, 'display', 'collaboration'), 'owner helper editor admin', 'read by the people in it and editors');
    is($t->who_gets($collab{private}, 'display', 'permission_denied'), 'guest member', 'and nobody else');
    is($t->who_gets($collab{public}, 'display', 'collaboration'), $EVERYONE, 'unless it is public');
    is($lock->($collab{private})->{lockedby_user}, 0, 'looking at one does not lock it');

    my %shown = ('collaboration.doctext' => 'Our draft', 'collaboration.author.title' => $t->title($owner), is_locked => 0, is_locked_by_me => 0, lockedby => undef);
    for my $case ([ private => helper => 1 ], [ private => editor => 1 ], [ public => owner => 1 ], [ public => guest => 0 ], [ public => member => 0 ]) {
        my ($which, $name, $in) = @$case;
        my %in = $in ? (members => [ map { { node_id => $_, title => $t->title($_), type => 'user' } } $owner, $helper ]) : (members => []);
        $t->sends($name => $collab{$which}, 'display', { %shown, %in, 'collaboration.title' => $t->title($collab{$which}), is_public => $which eq 'public' ? 1 : 0, can_access => $in, can_edit => $in },
            "$which, $name: the text" . ($in ? ', who is in it and an edit link' : ' and no edit link'));
    }
};

subtest 'one person edits a collaboration at a time' => sub {
    my $id = $collab{private};
    is($t->data($_ => $id, 'useredit')->{type}, 'permission_denied', "a $_ can't start") for qw(guest member);
    is($t->data($_ => $collab{public}, 'useredit')->{type}, 'collaboration', "even a public one is only shown to a $_") for qw(guest member);
    is($lock->($_)->{lockedby_user}, 0, 'and it stays unlocked') for values %collab;

    $t->sends(owner => $id, 'useredit', { type => 'collaborationEdit', 'collaboration.title' => $t->title($id), 'collaboration.public' => 0, 'members.#' => 2,
        'members.1.title' => $t->title($helper), can_manage_members => 0 }, 'the form');
    is($t->post($owner, "/api/collaborations/$id/action/lock")->{doctext}, 'Our draft', '... which asks for the text');
    is($lock->($id)->{lockedby_user}, $owner, 'and that locks it');

    my %locked = (is_locked => 1, 'lockedby.title' => $t->title($owner));
    $t->sends(owner => $id, 'display', { %locked, is_locked_by_me => 1, can_edit => 1 }, 'they see that they have it');
    $t->sends(helper => $id, 'display', { %locked, is_locked_by_me => 0, can_edit => 0 }, 'the others see who does');
    $t->sends(helper => $id, 'useredit', { type => 'collaboration', %locked, can_edit => 0 }, "and can't start");
    is($lock->($id)->{lockedby_user}, $owner, 'nor take it by trying');

    $t->sends(editor => $id, 'display', { %locked, can_edit => 1 }, 'an editor may take it over');
    is($lock->($id)->{lockedby_user}, $owner, 'but not by looking');
    $t->sends(editor => $id, 'useredit', { type => 'collaborationEdit', can_manage_members => 1 }, 'by editing');
    $t->post($t->editor, "/api/collaborations/$id/action/lock");
    is($lock->($id)->{lockedby_user}, $t->editor, 'they do');
};

subtest 'a lock left behind' => sub {
    my $id = $collab{private};
    my $leave = sub {
        my ($minutes) = @_;
        $DB->sqlUpdate('collaboration', { lockedby_user => $owner, -locktime => "NOW() - INTERVAL $minutes MINUTE" }, "collaboration_id=$id");
        $DB->{cache}->incrementGlobalVersion($t->fresh($id));
        $t->fresh($id);
    };
    $leave->(10);
    $t->sends(helper => $id, 'display', { is_locked => 1, can_edit => 0 }, 'holds for ten minutes');
    $leave->(20);
    $t->sends(helper => $id, 'display', { is_locked => 0, lockedby => undef, can_edit => 1 }, 'but not for twenty');
    is($t->data(helper => $id, 'useredit')->{type}, 'collaborationEdit', 'someone else can start right away');
    $t->post($helper, "/api/collaborations/$id/action/lock");
    is($lock->($id)->{lockedby_user}, $helper, 'and has it now');
};

subtest 'a collaboration with people missing' => sub {
    my $id = $t->node('left collaboration', 'collaboration', $GONE, { locktime => $t->field('NOW()', 'DUAL', '1=1'), lockedby_user => $GONE });
    $DB->sqlInsert('nodegroup', { nodegroup_id => $id, nodegroup_rank => 9, orderby => 9, node_id => $GONE });
    $t->fresh($id);
    $t->sends(editor => $id, 'display', { members => [], 'collaboration.author' => undef, 'collaboration.doctext' => '', is_locked => 1, lockedby => undef, can_edit => 1 }, 'still opens');
};

# ---- Documents --------------------------------------------------------------

subtest 'a document' => sub {
    my $id = $t->node('document', 'document', $owner, { doctext => 'The [rules]' });
    is($t->who_gets($id, 'display', 'document'), $EVERYONE, 'everyone can read it');
    my %shown = ('document.node_id' => $id, 'document.title' => $t->title($id), 'document.doctext' => 'The [rules]', 'document.author' => { node_id => $owner, title => $t->title($owner) });
    for my $case ([ guest => 0 ], [ member => 0 ], [ owner => 1 ], [ editor => 1 ], [ admin => 1 ]) {
        my ($name, $edits) = @$case;
        $t->sends($name => $id, 'display', { %shown, displaytype => 'display', can_edit => $edits }, "$name: the text, " . ($edits ? 'with' : 'without') . ' an edit button');
        $t->sends($name => $id, 'edit', { %shown, displaytype => $edits ? 'edit' : 'display', can_edit => $edits }, "$name: asking for the editor gets " . ($edits ? 'it' : 'the text'));
        is($t->page_data($name => $id, 'edit')->{type}, $edits ? 'document' : 'permission_denied', 'and as a page') unless $name eq 'owner';
    }
    is($t->who_gets($id, 'basicedit', 'basicedit'), 'admin', 'raw fields are for admins');
    $t->sends(guest => $t->node('bare document', 'document', $GONE), 'display', { 'document.doctext' => '', 'document.author' => undef }, 'one with no text, its author gone');
};

# ---- Drafts -----------------------------------------------------------------

subtest 'who sees a draft' => sub {
    my %status = map { $_ => $DB->getNode($_, 'publication_status')->{node_id} } qw(private shared findable public review removed nuked);
    my $MEMBERS = 'member owner helper editor admin';
    # what it is set to => [ who sees it, who can edit it ]; "helped" ones name the helper as a collaborator
    my %rule = (
        private  => [ 'owner', 'owner' ], shared  => [ 'owner', 'owner' ], findable => [ $MEMBERS, 'owner' ], public => [ $MEMBERS, 'owner' ],
        review   => [ 'owner editor admin', 'owner' ], removed => [ 'owner editor admin', 'owner' ],
        nuked    => [ 'owner editor admin', 'owner' ],
        'shared, helped' => [ 'owner helper', 'owner helper' ],
    );
    my $e2node = $t->node('where it goes', 'e2node');
    my $parent = $DB->getNode('parent_node', 'linktype')->{node_id};
    for my $case (sort keys %rule) {
        my ($status, $helped) = split /, /, $case;
        my ($see, $edit) = @{ $rule{$case} };
        my $id = $t->node("$case draft", 'draft', $owner, { doctext => 'Once upon a time', publication_status => $status{$status}, collaborators => $helped ? $t->title($helper) : '' });
        $DB->sqlInsert('links', { from_node => $id, to_node => $e2node, linktype => $parent });

        is($t->who_gets($id, 'display', 'draft'), $see, "$case: seen by $see");
        is($t->who_gets($id, 'display', 'findings'), join(' ', grep { my $n = $_; !grep { $_ eq $n } split / /, $see } split / /, $EVERYONE), 'the rest get "nothing found", not even its name');
        for my $name (split / /, $see) {
            $t->sends($name => $id, 'display', { 'draft.title' => $t->title($id), 'draft.doctext' => 'Once upon a time', 'draft.author.title' => $t->title($owner), 'draft.publication_status' => $status,
                'draft.is_author' => $name eq 'owner' ? 1 : 0, 'draft.can_edit' => $edit =~ /\b$name\b/ ? 1 : 0, 'draft.collaborators' => $helped ? $t->title($helper) : '',
                'draft.parent_e2node' => { node_id => $e2node, title => $t->title($e2node) } }, "$name: what it says, its state and where it would go");
        }
        unlike(encode_json($t->data(guest => $id)), qr/Once upon|\Q$case\E draft/, 'nothing of it for a guest');
        is($t->data(owner => $id, 'edit')->{type}, 'draft', 'its author edits it where it is');
    }
};

subtest 'a draft with parts missing' => sub {
    my $bare = $t->node('bare draft', 'draft', $owner, { publication_status => $GONE });
    $t->sends(owner => $bare, 'display', { 'draft.doctext' => '', 'draft.publication_status' => 'unknown', 'draft.parent_e2node' => undef, 'draft.collaborators' => '' }, 'no text, no state we know, nowhere to go');
    my $orphan = $t->node('orphan draft', 'draft', $GONE, { publication_status => $DB->getNode('public', 'publication_status')->{node_id} });
    $t->sends(member => $orphan, 'display', { 'draft.author' => undef, 'draft.is_author' => 0, 'draft.can_edit' => 0 }, 'its author gone');
};

$t->nobody_visited;
done_testing();
