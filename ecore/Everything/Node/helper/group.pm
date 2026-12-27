use Object::Pad;

role Everything::Node::helper::group;

field $group;        # the members, as node objects
field $flatgroup;    # and with groups among them opened up

method is_group { return 1 }
method group { return $group //= $self->_build_group }
method flatgroup { return $flatgroup //= $self->_flatten($self->group, {}) }

method _build_group
{
  my @members = map { $self->APP->node_by_id($_) } @{$self->NODEDATA->{group} || []};
  # A class can leave some out
  return [$self->can('_shows_member') ? grep { $self->_shows_member($_) } @members : @members];
}

method _flatten
{
  my ($members, $seen) = @_;

  my $output = [];

  foreach my $n (@{$members})
  {
    next if $seen->{$n->id};
    $seen->{$n->id} = 1;

    if($n->is_group)
    {
      push(@{$output}, @{$self->_flatten($n->group, $seen)});
    }else{
      push(@{$output}, $n);
    }
  }

  return $output;
}

# The database helpers save the change, bump the group's version and return the group freshly
# loaded. That copy is kept as is: saving this object's older one again could undo a change made
# meanwhile on another worker (#4315).

method group_remove
{
  my ($items_to_remove, $user) = @_;

  my $NODE = $self->NODEDATA;
  foreach my $item (@{$items_to_remove})
  {
    my $itemnode = $self->APP->node_by_id($item);
    unless($itemnode)
    {
      # No item node for id
      next;
    }
    $NODE = $self->DB->removeFromNodegroup($NODE, $itemnode->NODEDATA, $user->NODEDATA) || $NODE;
  }

  return $self->_group_changed($NODE);
}

method group_add
{
  my ($items_to_add, $user) = @_;

  my $NODE = $self->NODEDATA;
  foreach my $item (@{$items_to_add})
  {
    my $itemnode = $self->APP->node_by_id($item);
    unless($itemnode)
    {
      next;
    }
    next if grep { $_ eq $item } @{$NODE->{group} || []};
    $NODE = $self->DB->insertIntoNodegroup($NODE, $user->NODEDATA, $item) || $NODE;
  }

  return $self->_group_changed($NODE);
}

method _group_changed
{
  my ($NODE) = @_;
  $self->_set_row($NODE);
  $group = $self->_build_group;
  undef $flatgroup;
  return $self;
}

1;
