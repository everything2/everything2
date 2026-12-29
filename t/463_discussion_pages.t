#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 463_discussion_pages.t
#
# A usergroup's discussion as its members, outsiders and staff see it: the thread,
# the compact list, the edit and reply forms, and its Atom feed.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use XML::Parser;
use Everything;
use PageTest;

my $t = PageTest->new('debate') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $GONE = 2_000_000_001;    # no such node

my $starter = $t->someone(starter => $t->member());
my $reader  = $t->someone(reader  => $t->member());
my $leaver  = $t->member();
my $group   = $t->node('group', 'usergroup');
$DB->insertIntoNodegroup($t->fresh($group), -1, [ $starter, $reader ]);

# A discussion, a reply, a reply to that one, and a second reply
my $top = $t->node('plans', 'debate', $starter, { restricted => $group, doctext => 'What next?' });
$DB->sqlUpdate('debatecomment', { root_debatecomment => $top }, "debatecomment_id=$top");
sub reply {
    my ($title, $author, $parent, %data) = @_;
    my $id = $t->node($title, 'debatecomment', $author, { root_debatecomment => $top, parent_debatecomment => $parent, doctext => "The text of $title", %data });
    $DB->insertIntoNodegroup($t->fresh($parent), -1, $id);
    return $id;
}
my $first  = reply('first <reply> & more', $reader, $top);
my $nested = reply('nested', $starter, $first);
my $second = reply('second', $leaver, $top, doctext => 'long ' x 400);
$DB->sqlUpdate('node', { createtime => $_->[1] }, "node_id=$_->[0]") for
    [ $top, '2020-01-01 10:00:00' ], [ $first, '2020-01-02 10:00:00' ], [ $nested, '2020-01-03 10:00:00' ], [ $second, '2020-01-04 10:00:00' ];
$t->fresh($_) for $top, $first, $nested, $second;
$t->at_end(sub { $DB->sqlDelete('lastreaddebate', "debateroot_id=$top") });
my $MEMBERS = 'starter reader admin';

subtest 'who reads a discussion' => sub {
    for my $id ($top, $nested) {
        is($t->who_gets($id, $_, 'debatecomment'), $MEMBERS, $t->title($id) . ", $_: the group and admins") for qw(display compact);
        is($t->who_gets($id, $_, 'permission_denied'), 'guest member editor', "nobody else, whatever they ask for ($_)") for qw(display compact replyto);
    }
};

subtest 'the thread' => sub {
    my %shown = (
        'debatecomment.node_id'              => $top,
        'debatecomment.title'                => $t->title($top),
        'debatecomment.doctext'              => 'What next?',
        'debatecomment.author.title'         => $t->title($starter),
        'debatecomment.createtime'           => '2020-01-01 10:00:00',
        'usergroup'                          => { node_id => $group, title => $t->title($group) },
        'is_root'                            => 1,
        'parent'                             => undef,
        'display_mode'                       => 'full',
        'children.#'                         => 2,
        'children.0.node_id'                 => $first,
        'children.0.title'                   => $t->title($first),
        'children.0.author.title'            => $t->title($reader),
        'children.0.doctext'                 => 'The text of first <reply> & more',
        'children.0.children.#'              => 1,
        'children.0.children.0.title'        => $t->title($nested),
        'children.0.children.0.children'     => [],
        'children.1.title'                   => $t->title($second),
    );
    $t->sends($_->[0], $top, 'display', { %shown, can_edit => $_->[1], can_reply => 1 }, "$_->[0]: every comment under the one it answers" . ($_->[1] ? ', and an edit link' : ''))
        for [ starter => 1 ], [ reader => 0 ], [ admin => 1 ];

    $t->sends(reader => $nested, 'display', { is_root => 0, 'root.node_id' => $top, 'root.title' => $t->title($top), 'parent' => { node_id => $first, title => $t->title($first) },
        'usergroup.title' => $t->title($group), 'children' => [], can_edit => 0 }, 'a reply on its own page says what it answers');

    delete $shown{$_} for grep { /doctext/ } keys %shown;
    my $compact = $t->data(reader => $top, 'compact');
    $t->has($compact, { %shown, display_mode => 'compact', can_reply => 1 }, 'the compact view has the same comments');
    is($compact->{children}[0]{doctext} // $compact->{debatecomment}{doctext}, undef, 'without their text');
};

subtest 'reading marks it read' => sub {
    my $read = sub { return $t->field('dateread', 'lastreaddebate', "user_id=$reader AND debateroot_id=$top") };
    for my $view (qw(display compact)) {
        $DB->sqlDelete('lastreaddebate', "debateroot_id=$top");
        $t->data(reader => $first, $view);
        ok(!$read->(), "$view: not from a reply's page");
        $t->data(reader => $top, $view);
        ok($read->(), 'from the first page');
        $DB->sqlUpdate('lastreaddebate', { dateread => '2020-01-01 00:00:00' }, "user_id=$reader AND debateroot_id=$top");
        $t->data(reader => $top, $view);
        isnt($read->(), '2020-01-01 00:00:00', 'again on the next visit');
        is($t->count('lastreaddebate', "user_id=$reader AND debateroot_id=$top"), 1, 'with one mark for each reader');
    }
    ok(!$t->count('lastreaddebate', "user_id=" . $t->id_of('member') . " AND debateroot_id=$top"), 'someone turned away has read nothing');
};

subtest 'the edit form' => sub {
    $t->sends($_ => $first, 'edit', { type => 'debatecommentEdit', mode => 'edit', permission_denied => '(not sent)', 'debatecomment.node_id' => $first, 'debatecomment.title' => $t->title($first),
        'debatecomment.doctext' => 'The text of first <reply> & more', 'root' => { node_id => $top, title => $t->title($top) }, 'usergroup.title' => $t->title($group) }, "$_: starts with what it says")
        for qw(reader admin);
    $t->sends(starter => $first, 'edit', { permission_denied => 1, debatecomment => '(not sent)' }, "not for someone else in the group");
    is($t->page_data(starter => $first, 'edit')->{type}, 'permission_denied', 'as a page too');
    $t->sends($_ => $first, 'edit', { type => 'permission_denied', debatecomment => '(not sent)' }, "nor for a $_") for qw(guest member editor);
};

subtest 'the reply form' => sub {
    is($t->who_gets($first, 'replyto', 'debatecommentReplyto'), $MEMBERS, 'for anyone in the group');
    $t->sends(starter => $first, 'replyto', { mode => 'replyto', permission_denied => '(not sent)', 'debatecomment.node_id' => $first, 'parent.node_id' => $first, 'parent.title' => $t->title($first),
        'parent.doctext' => 'The text of first <reply> & more', 'parent.author.title' => $t->title($reader), 'root.node_id' => $top, 'usergroup.title' => $t->title($group) }, 'shows what it answers');
};

subtest 'the feed' => sub {
    my $feed = sub {
        my ($name, $id) = @_;
        $t->get($t->id_of($name), "/node/$id?displaytype=atom");
        return $t->route->content;
    };
    unlike($feed->($_, $top), qr/<feed|What next/, "not for a $_") for qw(guest member editor);

    for my $id ($top, $nested) {
        my $xml = $feed->(reader => $id);
        my (@text, %at);
        my $parsed = eval {
            XML::Parser->new(Handlers => {
                Start => sub { my ($p, $tag) = @_; push @text, {} if $tag eq 'entry'; $at{text} = ''; },
                Char  => sub { my ($p, $more) = @_; $at{text} .= $more; },
                End   => sub { my ($p, $tag) = @_; $text[-1]{$tag} //= $at{text} if @text; $at{feed} //= $at{text} if $tag eq 'title'; $at{updated} //= $at{text} if $tag eq 'updated'; },
            })->parse($xml);
            1;
        };
        ok($parsed, 'from ' . $t->title($id) . ': well-formed XML') or diag $@;
        is($at{feed}, $t->title($group) . ': ' . $t->title($top), "named after the group and the discussion");
        is_deeply([ map { $_->{title} } @text ], [ map { $t->title($_) } $second, $nested, $first, $top ], 'every comment, newest first');
        is($at{updated}, '2020-01-04T10:00:00Z', 'dated by the newest');
        is_deeply([ map { $_->{name} } @text ], [ map { $t->title($_) } $leaver, $starter, $reader, $starter ], 'each with who wrote it');
        is($text[2]{content}, '<p>The text of first  & more</p>', 'and what it says, as HTML the site would show');
        ok(length $text[0]{content} < 1100 && $text[0]{content} =~ /&hellip;\z/, 'a long one is cut short');
    }
};

subtest 'whose discussion it is' => sub {
    my %for = (0 => 'editor admin', 1 => 'admin');    # as old discussions have it: Content Editors, gods
    for my $restricted (sort keys %for) {
        my $id = $t->node("for $restricted", 'debate', $starter, { restricted => $restricted });
        is($t->who_gets($id, 'display', 'debatecomment'), $for{$restricted}, "restricted to $restricted: read by $for{$restricted}");
        my $name = $restricted ? 'gods' : 'Content Editors';
        $t->sends(admin => $id, $_, { 'usergroup.title' => $name }, "$_: as $name discussion") for qw(display compact replyto edit);
        like(do { $t->get($t->root, "/node/$id?displaytype=atom"); $t->route->content }, qr/<title>$name: /, 'in the feed as well');
    }
};

subtest 'comments with something missing' => sub {
    my $orphan = reply('by nobody', $GONE, $second);
    $DB->sqlInsert('nodegroup', { nodegroup_id => $second, nodegroup_rank => 9, orderby => 9, node_id => $GONE });
    $t->fresh($second);
    $t->sends(reader => $second, $_, { 'children.#' => 1, 'children.0.node_id' => $orphan, 'children.0.author' => undef }, "$_: a reply whose author is gone stays; one that is gone doesn't") for qw(display compact);
    $t->sends(reader => $orphan, $_, { 'debatecomment.title' => $t->title($orphan), 'debatecomment.author' => undef }, "$_: it has a page of its own") for qw(display compact replyto);
    $t->sends(admin => $orphan, 'edit', { 'debatecomment.author' => undef }, 'and an admin can edit it');
    $t->get($reader, "/node/$orphan?displaytype=atom");
    like($t->route->content, qr{<name>Unknown</name>}, 'the feed says its author is unknown');

    my $lost = $t->node('lost', 'debatecomment', $starter, { root_debatecomment => $GONE, parent_debatecomment => $GONE });
    is($t->who_gets($lost, $_, 'permission_denied'), 'guest member starter reader editor', "$_: a reply to a discussion that is gone is nobody's") for qw(display edit);
    $t->sends(admin => $lost, 'display', { root => undef, parent => undef, 'debatecomment.title' => $t->title($lost) }, 'but an admin can open it');
    $t->get($t->root, "/node/$lost?displaytype=atom");
    is($t->status, 404, 'though it has no feed');
};

$t->nobody_visited;
done_testing();
