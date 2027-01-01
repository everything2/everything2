use Object::Pad;

class Everything::Node::draft :isa(Everything::Node::writeup);

use POSIX;
use Everything::Markup;
use Everything::Dates;
use Everything::Search;
use Everything::SecurityLog qw(:events);

# Private, unless something else is said
sub on_insert
{
  my ($self, $user) = @_;
  my $row = $self->NODEDATA;
  $row->{publication_status} ||= $self->DB->getNode('private', 'publication_status')->{node_id};
  $self->DB->updateNode($row, $user ? $user->NODEDATA : '');
  return;
}

# No two drafts or writeups of an author have the same title
sub on_save
{
  my ($self, $user) = @_;
  my $row = $self->NODEDATA;
  my $title = $self->_free_title;
  return if $title eq $row->{title};

  # Whoever is asking may not be able to: a vote on the author's writeup comes here too
  return unless $user && $self->DB->canUpdateNode($user->NODEDATA, $row);
  $row->{title} = $title;
  $self->DB->updateNode($row, $user->NODEDATA);
  return;
}

# Its title, with a number added if its author has another of that name
sub _free_title
{
  my ($self) = @_;
  my ($DB, $row) = ($self->DB, $self->NODEDATA);
  my ($author_id, $type_id, $node_id) = map { ($row->{$_} // '') =~ /\A(\d+)\z/ ? $1 : 0 } qw(author_user type_nodetype node_id);

  my $wanted = Everything::Node->clean_title($row->{title}) || 'untitled draft';
  my ($title, $count) = ($wanted, 0);
  $title = $wanted . ' (' . ++$count . ')'
    while $DB->sqlSelect('node_id', 'node', 'title=? AND type_nodetype=? AND author_user=? AND node_id!=?', '',
        [ $title, $type_id, $author_id, $node_id ])
      || $DB->sqlSelect('writeup_id', 'node e2 JOIN writeup ON e2.node_id=parent_e2node JOIN node wu ON wu.node_id=writeup_id',
        'e2.title=? AND wu.author_user=?', '', [ $title, $author_id ]);
  return $title;
}

# The votes and C!s it had as a writeup go with it. Someone from before October 29, 2008, who hasn't recalculated
# their XP keeps the count of them (xpHistoryCache, which goes once they have).
sub on_delete
{
  my ($self) = @_;
  my ($DB, $id, $author_id) = ($self->DB, $self->node_id, $self->author_user);
  my @kept = $author_id < 1960662 ? $DB->sqlSelect('upvotes, cools', 'xpHistoryCache', 'xpHistoryCache_id=?', '', [$author_id]) : ();

  my $votes = int $DB->sqlDelete('vote', 'vote_id=?', [$id]);
  my $cools = int $DB->sqlDelete('coolwriteups', 'coolwriteups_id=?', [$id]);
  return unless @kept;

  my $reputation = $self->NODEDATA->{reputation};
  my $upvotes = ($votes + $reputation) / 2;
  # ... if the voting history was lost in Node Heaven, improvise:
  $upvotes = $reputation if $votes < $reputation || $upvotes != int $upvotes;
  return unless $upvotes || $cools;

  $DB->sqlUpdate('xpHistoryCache', { upvotes => $upvotes + $kept[0], cools => $cools + $kept[1] }, 'xpHistoryCache_id=?', [$author_id]);
  return;
}

# It may be meant for an e2node, but it isn't in one
sub page_header { return {} }

# Who a draft is open to depends on its publication status:
#
#   private            its collaborators may read it
#   shared             its collaborators may read and edit it
#   findable, public   any member may read it, and its collaborators edit it
#   review             editors may read it, as may its collaborators
#   removed, nuked     the same (2014)
#
# An editor who is also a collaborator may edit one that's removed or up for review. The author may always
# do both and a guest neither, and while its author's account is locked it's closed to everyone else,
# except that editors still read what was removed.
sub can_read_node
{
  my ($self, $user) = @_;
  return 0 if !$user || $user->is_guest;
  return 1 if $self->is_by($user);

  my $status = $self->publication_status or return 0;
  my $is_editor = $user->is_editor;
  return 1 if $is_editor && ($status eq 'removed' || $status eq 'nuked');
  return 0 if $self->_author_is_locked;
  return 1 if $status eq 'public' || $status eq 'findable' || ($is_editor && $status eq 'review');
  return $self->is_collaborator($user);
}

sub can_edit
{
  my ($self, $user) = @_;
  return 0 if !$user || $user->is_guest;
  return 1 if $self->is_by($user);

  my $status = $self->publication_status or return 0;
  return 0 if $status eq 'private' || $status eq 'nuked';
  return 0 if ($status eq 'removed' || $status eq 'review') && !$user->is_editor;
  return 0 if $status ne 'removed' && $self->_author_is_locked;
  return $self->is_collaborator($user);
}

sub is_by
{
  my ($self, $user) = @_;
  return ($self->author_user // 0) == $user->node_id ? 1 : 0;
}

# The status's name. Searches and lists may have only part of the draft's row, so it's looked up if it's missing.
sub publication_status
{
  my ($self) = @_;
  my $row = $self->NODEDATA;
  ($row->{publication_status}, $row->{collaborators}) =
    $self->DB->sqlSelect('publication_status, collaborators', 'draft', 'draft_id=' . $self->node_id)
    unless $row->{publication_status};

  my $status = $self->DB->getNodeById($row->{publication_status});
  return $status && $status->{type}{title} eq 'publication_status' ? $status->{title} : undef;
}

# Is the user named as a collaborator, or in a usergroup that is? "everybody" is any member.
sub is_collaborator
{
  my ($self, $user) = @_;
  foreach my $name (split /,/, $self->NODEDATA->{collaborators} // '')
  {
    $name =~ s/^\s+|\s+$//g;
    next unless length $name;
    return 1 if lc $name eq 'everybody' || lc $name eq lc $user->title || $user->in_group($name);
  }
  return 0;
}

sub _author_is_locked
{
  my ($self) = @_;
  return $self->DB->sqlSelect('acctlock', 'user', 'user_id=' . int($self->author_user // 0)) ? 1 : 0;
}

# Has it been out in the world before? One that was voted on as a writeup, or came back from Node Heaven,
# isn't news: publishing it again is hidden from New Writeups by default.
sub was_published
{
  my ($self) = @_;
  my $id = $self->node_id;
  return 1 if $self->DB->sqlSelect('vote_id', 'vote', "vote_id=$id", 'LIMIT 1');
  my $first_note = $self->DB->sqlSelect('LEFT(notetext, 25)', 'nodenote',
    "nodenote_nodeid=$id AND noter_user=0", 'ORDER BY timestamp, nodenote_id LIMIT 1');
  return ($first_note // '') eq 'Restored from Node Heaven' ? 1 : 0;
}

# The id of the e2node it's meant for, if it has been attached to one (a parent_node link)
sub attached_to
{
  my ($self) = @_;
  my $linktype = $self->_attachment_linktype or return;
  return $self->DB->sqlSelect('to_node', 'links', 'from_node=' . $self->node_id . " AND linktype=$linktype");
}

# It has at most one. Attaching it to nothing detaches it.
sub attach_to
{
  my ($self, $e2node_id) = @_;
  my $linktype = $self->_attachment_linktype or return 0;
  $self->DB->sqlDelete('links', 'from_node=' . $self->node_id . " AND linktype=$linktype");
  return 1 unless $e2node_id;
  return $self->DB->sqlInsert('links', { from_node => $self->node_id, to_node => int($e2node_id), linktype => $linktype });
}

sub _attachment_linktype
{
  my ($self) = @_;
  return $self->DB->getId($self->DB->getNode('parent_node', 'linktype'));
}

# Does it say anything? This is the text as saved: the editor saves just before it publishes.
sub has_text
{
  my ($self) = @_;
  return Everything::Markup->visible_length($self->DB->sqlSelect('doctext', 'document', 'document_id=' . $self->node_id)) ? 1 : 0;
}

# Save changes to it, as a hash of its fields, and leave everything else as it is now, whatever this object says.
# It's locked while that happens: if somebody is publishing it, one waits for the other.
#
# With a status (the id of one), only if that is still the one it has.
#
# Returns 1 when they're saved, 0 when it isn't a draft with that status any more (published meanwhile, or
# deleted), and nothing when they couldn't be saved.
sub change
{
  my ($self, $changes, $status_id) = @_;
  my ($DB, $id) = ($self->DB, $self->node_id);
  my $saved;

  my $done = $DB->transactionWrap(sub {
    $saved = 0;
    $DB->{dbh}->do('SELECT node_id FROM node WHERE node_id=? FOR UPDATE', {}, $id);
    my $row = $DB->getNodeById($id, 'force') or return;
    return unless $row->{type}{title} eq 'draft';
    return if defined $status_id && ($row->{publication_status} || 0) != $status_id;

    # What updateNode writes is where this differs from what's stored
    $DB->updateNode({ %$row, %$changes }, -1, undef, 'skip maintenance');
    $saved = 1;
  }, 3);
  return $saved if $done;

  $DB->getNodeById($id, 'force');    # this worker's copy may have the changes
  return;
}

# Publish it in an e2node, as a writeup of that type. $how can have an author_id to publish it as another
# account, a feedback_policy_id, and notnew to keep it out of New Writeups.
#
# Returns { writeup => what it became }, or { error => 'already_have_writeup' (with its writeup_id),
# 'node_locked' or 'publish_failed' }, when nothing has changed.
#
# Its author earns 5 XP, unless they published it as someone else or in a maintenance node.
sub publish
{
  my ($self, $user, $e2node, $writeuptype, $how) = @_;
  my $is_maintenance = $e2node->is_maintenance;
  my $author_id = $how->{author_id} || $self->author_user;

  my $result = $self->_become_writeup($e2node, $writeuptype, {
    author_id          => $author_id,
    feedback_policy_id => $how->{feedback_policy_id},
    notnew             => $how->{notnew} || $is_maintenance,
  });
  my $writeup = $result->{writeup} or return $result;

  $self->_try('note', sub { $e2node->add_note('Published from draft', $user) });
  $writeup->_recount_authors($user);
  return $result if $is_maintenance || $author_id != $user->node_id;

  $user->add_xp(5);
  $self->_try('last noded', sub {
    my $settings = $user->VARS;
    $settings->{lastnoded} = $self->node_id;
    $user->set_vars($settings);
  });
  $self->_try('announcement', sub { $writeup->announce });
  return $result;
}

# Put back a writeup that was removed, with the date, votes and C!s it had, and the 5 XP its author lost.
# It isn't news, so it stays out of New Writeups. Returns what publish does.
sub republish
{
  my ($self, $user, $e2node, $writeuptype) = @_;

  my $result = $self->_become_writeup($e2node, $writeuptype, { restoring => 1, notnew => 1 });
  my $writeup = $result->{writeup} or return $result;

  my $author = $self->APP->node_by_id($self->author_user);
  my $by = $author ? $author->title : 'unknown';
  $self->_try('note', sub { $e2node->add_note("Republished writeup by $by", $user) });
  $writeup->_recount_authors($user);
  $writeup->_give_author_xp(5) unless $e2node->is_maintenance;
  Everything::SecurityLog->record(SECLOG_NODE_REMOVE, $user,
    $user->title . ' republished "' . $writeup->title . "\" by $by", $writeup);
  return $result;
}

# All of it happens or none of it does, with the e2node locked so that two at once can't both be somebody's
# only writeup there.
sub _become_writeup
{
  my ($self, $e2node, $writeuptype, $how) = @_;
  my ($DB, $id, $e2node_id) = ($self->DB, $self->node_id, $e2node->node_id);
  my $writeup_type = $DB->getType('writeup')->{node_id};
  my $author_id = int($how->{author_id} || $self->author_user);
  my $notnew = $how->{notnew} ? 1 : 0;
  my $title = $e2node->title . ' (' . $writeuptype->title . ')';
  my $refused;

  my $done = $DB->transactionWrap(sub {
    my $dbh = $DB->{dbh};
    unless (eval { $dbh->do('SELECT node_id FROM node WHERE node_id=? FOR UPDATE', {}, $e2node_id) })
    {
      $refused = { error => 'node_locked' };
      return;
    }

    # One each. Putting back a removed one is an editor's decision.
    my $already = $how->{restoring} ? undef : $dbh->selectrow_array('SELECT writeup_id FROM writeup
      JOIN node ON node_id=writeup_id WHERE parent_e2node=? AND author_user=? AND type_nodetype=? LIMIT 1',
      {}, $e2node_id, $author_id, $writeup_type);
    if ($already)
    {
      $refused = { error => 'already_have_writeup', writeup_id => int $already };
      return;
    }

    $DB->sqlUpdate('node', {
      type_nodetype => $writeup_type,
      title         => $title,
      author_user   => $author_id,
    }, "node_id=$id");

    # It may have been a writeup before, and have its C!s still
    $DB->sqlInsert('writeup', {
      writeup_id         => $id,
      parent_e2node      => $e2node_id,
      wrtype_writeuptype => $writeuptype->node_id,
      notnew             => $notnew,
      cooled             => int($DB->sqlSelect('COUNT(*)', 'coolwriteups', "coolwriteups_id=$id") || 0),
      feedback_policy_id => int($how->{feedback_policy_id} || 0),
      $how->{restoring} ? (publishtime => $self->createtime) : (-publishtime => 'NOW()'),
    });

    # A writeup keeps its draft row, with no status and nobody else working on it
    $DB->sqlUpdate('draft', { publication_status => 0, collaborators => '' }, "draft_id=$id");
    $self->attach_to(undef);

    $DB->insertIntoNodegroup($e2node->NODEDATA, -1, $self->NODEDATA, $how->{restoring} ? undef : $e2node->place_for($writeuptype));
    $DB->sqlInsert('newwriteup', { node_id => $id, notnew => $notnew });
  }, 3);
  return $refused if $refused;
  unless ($done)
  {
    # This worker's copy of the e2node may list it
    $DB->getNodeById($e2node_id, 'force');
    return { error => 'publish_failed' };
  }

  Everything::Search->remove_title($id, $self->title);    # its e2node is what a search finds

  # Every worker has it as a draft
  $DB->getCache->incrementGlobalVersion($self->NODEDATA);
  $DB->getCache->removeNode($self->NODEDATA);
  $self->refresh_new_writeups;

  return { writeup => $self->APP->node_by_id($id) };
}

sub neglected_drafts_reference
{
  my ($self) = @_;

  my $outdata = {};
  foreach my $key (qw|author parent|)
  {
    unless(UNIVERSAL::isa($self->$key, "Everything::Node::null"))
    {
      $outdata->{$key} = $self->$key->json_reference;
    }
  }

  foreach my $key (qw|title node_id|)
  {
    $outdata->{$key} = $self->NODEDATA->{$key};
  }

  if(defined($self->notes->[0]))
  {
    $outdata->{nodenote_id} = $self->notes->[0]->{nodenote_id};
    $outdata->{days} = POSIX::floor((time()-Everything::Dates->epoch($self->notes->[0]->{timestamp}))/86400);
  }

  return $outdata;
}

1;
