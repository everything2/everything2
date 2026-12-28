use Object::Pad;

class Everything::Node::draft :isa(Everything::Node::writeup);

use POSIX;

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
    $outdata->{days} = POSIX::floor((time()-$self->APP->convertDateToEpoch($self->notes->[0]->{timestamp}))/86400);
  }

  return $outdata;
}

1;
