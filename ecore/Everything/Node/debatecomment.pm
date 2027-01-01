use Object::Pad;

class Everything::Node::debatecomment :isa(Everything::Node::document);

## no critic (ProhibitBuiltinHomonyms)

# Discussions belong to a usergroup: the root comment's `restricted` field names it. Legacy
# rows use 0 (or empty) for Content Editors and 1 for gods. Admins can read every discussion.
my $CONTENT_EDITORS = 923653;
my $GODS            = 114;
my $E2GODS          = 829913;

sub can_access
{
  my ($self, $user) = @_;

  return 1 if $user->is_admin;

  my $root_id = $self->NODEDATA->{root_debatecomment} || $self->node_id;
  my $root = $root_id == $self->node_id ? $self : $self->APP->node_by_id($root_id);
  return 0 unless $root;

  my $restricted_id = $root->NODEDATA->{restricted} || $CONTENT_EDITORS;
  $restricted_id = $GODS if $restricted_id == 1;

  my $group = $self->DB->getNodeById($restricted_id);
  return $user->has_role($group);
}

sub can_read_node
{
  my ($self, $user) = @_;
  return $self->can_access($user);
}

# This user has read the discussion it's in, as of now
sub mark_read_by
{
  my ($self, $user) = @_;
  my $root_id = int($self->NODEDATA->{root_debatecomment} || $self->node_id);
  my $row = 'user_id=' . int($user->node_id) . " AND debateroot_id=$root_id";
  my $DB = $self->DB;
  return $DB->sqlUpdate('lastreaddebate', { -dateread => 'NOW()' }, $row) if $DB->sqlSelect('debateroot_id', 'lastreaddebate', $row);
  return $DB->sqlInsert('lastreaddebate', { user_id => $user->node_id, debateroot_id => $root_id, -dateread => 'NOW()' });
}

# The ids of the replies to it, and of the replies to those
sub reply_ids
{
  my ($self) = @_;
  my @ids;
  foreach my $id (@{$self->NODEDATA->{group} || []})
  {
    my $reply = $self->APP->node_by_id($id);
    push @ids, $id, $reply ? $reply->reply_ids : ();
  }
  return @ids;
}

# Notify those in its usergroup who want to hear of a new discussion, or of a new reply in one. Whoever
# wrote it isn't told. Returns how many were.
sub tell_members
{
  my ($self) = @_;
  my $row = $self->NODEDATA;
  my $is_reply = $row->{parent_debatecomment};
  my $notification = $self->APP->node_by_name($is_reply ? 'newcomment' : 'newdiscussion', 'notification') or return 0;

  # A discussion for gods is for all of e2gods
  my $group_id = $row->{restricted} or return 0;
  my $group = $self->APP->node_by_id($group_id == $GODS && !$is_reply ? $E2GODS : $group_id) or return 0;
  return 0 unless $group->isa('Everything::Node::usergroup');

  # What the notification is drawn from (Everything::Notifications)
  my $about = { node_id => int $self->node_id, uid => int $self->author_user,
    $is_reply ? (root => int($row->{root_debatecomment} || 0)) : (gid => int $group_id) };

  my $told = 0;
  foreach my $id (grep { $_ != $self->author_user } $group->member_ids)
  {
    my $member = $self->APP->node_by_id($id);
    next unless $member && $member->wants_notification($notification->node_id);
    $notification->send_to($id, $about);
    $told++;
  }
  return $told;
}

# Deletes the replies too, and returns how many comments that was in all
sub delete
{
  my ($self, $user) = @_;

  my $count = 0;
  foreach my $reply (map { $self->APP->node_by_id($_) } @{$self->NODEDATA->{group} || []})
  {
    $count += $reply->delete($user) if $reply;
  }

  return $self->SUPER::delete($user) ? $count + 1 : $count;
}

1;
