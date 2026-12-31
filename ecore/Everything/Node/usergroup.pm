use Object::Pad;

class Everything::Node::usergroup :isa(Everything::Node::document) :does(Everything::Node::helper::group);

# Membership of these brings powers over the whole site, so only admins change who's in them or their settings.
# Editors and a group's owner manage the others.
my %STAFF = map { $_ => 1 } ('gods', 'e2gods', 'content editors');

sub is_staff
{
  my ($self) = @_;
  return $STAFF{lc $self->title} ? 1 : 0;
}

# The node_id of the user who runs it, or 0
sub owner_id
{
  my ($self) = @_;
  return int($self->parameter('usergroup_owner') || 0);
}

sub is_owned_by
{
  my ($self, $user) = @_;
  return $self->owner_id && $self->owner_id == $user->node_id ? 1 : 0;
}

# Whether the messages sent to it are kept, for its members to read back
sub keeps_messages
{
  my ($self) = @_;
  return $self->parameter('allow_message_archive') ? 1 : 0;
}

# Every user in it, with those in the groups that are in it
sub member_ids
{
  my ($self) = @_;
  return map { $_->node_id } grep { $_->type->title eq 'user' } @{$self->flatgroup};
}

# What has been posted to it that $viewer may read, newest first: { node, linkedtime, linkedby }
sub weblog
{
  my ($self, $viewer, $limit) = @_;
  my $csr = $self->DB->sqlSelectMany('to_node, linkedtime, linkedby_user', 'weblog',
    'removedby_user=0 AND weblog_id=' . $self->node_id, 'ORDER BY linkedtime DESC');

  my @posts;
  while (@posts < $limit and my $row = $csr->fetchrow_hashref)
  {
    my $node = $self->APP->node_by_id($row->{to_node});
    next unless $node && $node->can_read_node($viewer);
    push @posts, { node => $node, linkedtime => $row->{linkedtime}, linkedby => scalar $self->APP->node_by_id($row->{linkedby_user}) };
  }
  $csr->finish;
  return \@posts;
}

sub json_display
{
  my ($self) = @_;
  my $values = $self->SUPER::json_display();

  my $group = [];

  foreach my $user (@{$self->group})
  {
    push @$group,$user->json_reference;
  }

  if(scalar(@$group) > 0)
  {
    $values->{group} = $group;
  }

  return $values;
}


# Send $text to everybody in it, and in the groups in it, from $author: once each, and not to who ignores the group or
# them. For the user class's send_message, which has the options. Returns { success => 1, sent_to => [names],
# blocked_by => [names of who ignores $author] } or { success => 0, error }.
sub send_to_members
{
  my ($self, $author, $text, %how) = @_;
  my $DB = $self->DB;
  my ($id, $from) = ($self->node_id, $author->node_id);

  # A site account such as Virgil tells groups that it isn't in
  return { success => 0, error => 'You are not a member of ' . $self->title }
    unless $how{bypass_membership} || $author->has_role($self);

  my (%ignores_group, %ignores_author);
  foreach my $row (@{ $DB->{dbh}->selectall_arrayref("SELECT messageignore_id, ignore_node FROM messageignore
    WHERE ignore_node IN ($id, $from)") || [] })
  {
    $ignores_group{$row->[0]} = 1 if $row->[1] == $id;
    $ignores_author{$row->[0]} = 1 if $row->[1] == $from;
  }

  my $row = { msgtext => ($how{online_only} ? 'OnO: ' : '') . $text, author_user => $from, archive => 0 };
  my (@sent_to, @blocked_by, %seen);
  foreach my $member (grep { $_->isa('Everything::Node::user') } @{$self->flatgroup})
  {
    my $member_id = $member->node_id;
    next if $seen{$member_id}++ || $ignores_group{$member_id};
    if ($ignores_author{$member_id}) { push @blocked_by, $member->title; next }
    next if $how{online_only} && !$member->takes_online_only;

    $DB->sqlInsert('message', { %$row, for_user => $member_id, for_usergroup => $id });
    push @sent_to, $member->title;
  }

  # The group's own copy, for its archive
  $DB->sqlInsert('message', { %$row, for_user => $id, for_usergroup => $id })
    if $self->keeps_messages;
  $DB->sqlInsert('message_outbox', $row) if @sent_to;

  return { success => 1, sent_to => \@sent_to, blocked_by => \@blocked_by };
}

sub deliver_message
{
  my ($self, $messagedata) = @_;

  # A group in a group in the first one: it has had this message
  if($messagedata->{through}{$self->node_id})
  {
    return {"errors" => 1, "errortext" => ["Recursion limit reached"]};
  }
  $messagedata = { %$messagedata, through => { %{$messagedata->{through} || {}}, $self->node_id => 1 } };

  # Check if sender is member of usergroup
  # Skip this check if for_usergroup is already set - this means we're being called
  # as an embedded/nested usergroup from a parent group, and the parent already
  # verified membership
  unless ($messagedata->{for_usergroup}) {
    my $sender = ref($messagedata->{from}) ? $messagedata->{from} : $self->APP->node_by_id($messagedata->{from});
    unless ($sender && $sender->has_role($self)) {
      return {"errors" => 1, "errortext" => ["You are not a member of ".$self->title]};
    }
  }

  # Set for_usergroup field so replies work correctly
  # Only set if not already set (prevents nested groups from overwriting parent group)
  $messagedata->{for_usergroup} ||= $self->node_id;

  my $responses = {};

  # Get list of users ignoring this usergroup
  my $csr = $self->DB->sqlSelectMany('messageignore_id', 'messageignore',
    'ignore_node='.$self->node_id);
  my %ignores = ();
  while (my ($ig) = $csr->fetchrow) {
    $ignores{$ig} = 1;
  }
  $csr->finish;

  foreach my $groupmember (@{$self->group || []})
  {
    # Skip users who are ignoring this usergroup
    next if $ignores{$groupmember->node_id};

    if($groupmember->can("deliver_message"))
    {
      my $response = $groupmember->deliver_message($messagedata);

      foreach my $key("successes", "errors", "ignores")
      {
        $responses->{$key} ||= 0;
        $responses->{$key} += $response->{$key} || 0;
      }

      if($response->{errortext})
      {
        $responses->{errortext} ||= [];
        push @{$responses->{errortext}},$response->{errortext};
      }
    }
  }

  # Check if usergroup itself should get archive copy
  if ($self->keeps_messages) {
    my $author_id = ref($messagedata->{from}) ? $messagedata->{from}->node_id : $messagedata->{from}{node_id};
    $self->DB->sqlInsert('message', {
      msgtext => $messagedata->{message},
      author_user => $author_id,
      for_user => $self->node_id,
      for_usergroup => $self->node_id,
      archive => 0
    });
  }

  return $responses;
}


1;
