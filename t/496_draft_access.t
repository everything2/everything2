#!/usr/bin/perl
# Who may read and edit a draft, by its publication status (#5067): Everything::Node::draft's
# can_read_node and can_edit, asked for every status by everyone it could matter to.
use strict;
use warnings;
use FindBin;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5), "$FindBin::Bin/lib";
use Test::More;
use Everything;
use Everything::Node::draft;
use TestSeed;

initEverything 'everything';
plan skip_all => 'dev only' unless $Everything::CONF->is_development;

my $author = TestSeed::make_user($DB, $APP, label => 'drauth');
END { TestSeed::cleanup($DB) if $DB }

my %who = (
    author   => $APP->get_blessed_node($author),
    named    => $APP->node_by_name('normaluser1', 'user'),
    in_group => $APP->node_by_name('genericdev', 'user'),
    member   => $APP->node_by_name('normaluser3', 'user'),
    editor   => $APP->node_by_name('genericeditor', 'user'),
    admin    => $APP->node_by_name('root', 'user'),
    guest    => $APP->node_by_name('Guest User', 'user'),
);
my @who = qw(author named in_group member editor admin guest);

sub draft {
    my ($status, $collaborators) = @_;
    my $node = $DB->getNode($status, 'publication_status') or BAIL_OUT("no publication status '$status'");
    return Everything::Node::draft->new({
        node_id => 1, author_user => $author->{node_id}, title => "a $status draft",
        publication_status => $node->{node_id}, collaborators => $collaborators });
}

sub allowed {
    my ($may, $draft) = @_;
    return join ' ', grep { $draft->$may($who{$_}) } @who;
}

# status => who reads it, who edits it, when it names normaluser1 and the edev usergroup
my %open_to = (
    private  => ['author named in_group',                     'author'],
    shared   => ['author named in_group',                     'author named in_group'],
    findable => ['author named in_group member editor admin', 'author named in_group'],
    public   => ['author named in_group member editor admin', 'author named in_group'],
    review   => ['author named in_group editor admin',        'author'],
    removed  => ['author named in_group editor admin',        'author'],
    nuked    => ['author named in_group editor admin',        'author'],
);
foreach my $status (sort keys %open_to) {
    my $draft = draft($status, ' NormalUser1 ,edev,, no such account');
    is(allowed(can_read_node => $draft), $open_to{$status}[0], "$status: who may read it");
    is(allowed(can_edit      => $draft), $open_to{$status}[1], "$status: who may edit it");
}

# With no collaborators
is(allowed(can_read_node => draft($_, '')), 'author', "$_, naming nobody: only its author reads it") foreach qw(private shared);
is(allowed(can_edit      => draft($_, '')), 'author', "$_, naming nobody: only its author edits it") foreach sort keys %open_to;
is(allowed(can_edit => draft('shared', 'Everybody')), 'author named in_group member editor admin', 'everybody is any member');
is(allowed(can_edit => draft($_, 'genericeditor')), 'author editor', "$_: an editor who is named may edit it") foreach qw(removed review);

# While the author's account is locked
$DB->sqlUpdate('user', { acctlock => $who{admin}->node_id }, "user_id=$author->{node_id}");
is(allowed(can_read_node => draft($_, 'normaluser1')), 'author', "$_, author locked: closed to the others") foreach qw(private shared findable public review);
is(allowed(can_read_node => draft($_, 'normaluser1')), 'author editor admin', "$_, author locked: editors still read it") foreach qw(removed nuked);
is(allowed(can_edit => draft($_, 'normaluser1')), 'author', "$_, author locked: only they edit it") foreach qw(shared public);
$DB->sqlUpdate('user', { acctlock => 0 }, "user_id=$author->{node_id}");

# A list may hold only part of the row; and a status that isn't one opens it to nobody else
my $made = $DB->insertNode("draft access $$", 'draft', $author, { doctext => '<p>x</p>', collaborators => 'normaluser1',
    publication_status => $DB->getNode('shared', 'publication_status')->{node_id} });
my $partial = Everything::Node::draft->new({ node_id => $made, author_user => $author->{node_id} });
is(allowed(can_edit => $partial), 'author named', 'the status and collaborators are looked up when they are missing');
is($partial->publication_status, 'shared', '  and the status has its name');
my $odd = Everything::Node::draft->new({ node_id => $made, author_user => $author->{node_id}, publication_status => $author->{node_id}, collaborators => 'everybody' });
is(allowed(can_read_node => $odd), 'author', 'a status that is not a publication status');
ok(!$partial->can_read_node(undef), 'nobody at all');

# The e2node it's meant for
my $draft = $APP->node_by_id($made);
my @e2nodes = map { $DB->insertNode("draft access $_ $$", 'e2node', $author, {}) } 1, 2;
ok(!$draft->attached_to, 'not attached to an e2node to start with');
$draft->attach_to($_) foreach @e2nodes;
is($draft->attached_to, $e2nodes[1], 'attached to one, and only the last');
is($DB->sqlSelect('COUNT(*)', 'links', "from_node=$made"), 1, '  with one link');
$draft->attach_to(undef);
ok(!$draft->attached_to, 'and detached');

# Whether it was out before
is($draft->was_published, 0, 'a new draft was never published');
$DB->sqlInsert('nodenote', { nodenote_nodeid => $made, noter_user => 0, notetext => 'Restored from Node Heaven by an editor', -timestamp => 'NOW()' });
is($draft->was_published, 1, 'one restored from Node Heaven was');
$DB->sqlDelete('nodenote', "nodenote_nodeid=$made");
$DB->sqlInsert('vote', { vote_id => $made, voter_user => $who{member}->node_id, weight => 1 });
is($draft->was_published, 1, 'and one that has votes');
$DB->sqlDelete('vote', "vote_id=$made");

$DB->nukeNode($DB->getNodeById($_), -1, 0, 1) foreach $made, @e2nodes;
done_testing();
