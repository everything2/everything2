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


sub deliver_message
{
  my ($self, $messagedata) = @_;

  $messagedata->{recurse_counter} ||= 0;
  $messagedata->{recurse_counter}++;
  if($messagedata->{recurse_counter} > 100)
  {
    return {"errors" => 1, "errortext" => ["Recursion limit reached"]};
  }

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
  if ($self->APP->getParameter($self->node_id, 'allow_message_archive')) {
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
