package Everything::Node::helper::group;

use Moose::Role;

has 'is_group' => (is => 'ro', default => 1);
has 'flatgroup' => (is => 'ro', lazy => 1, builder => '_build_flatgroup');
has 'group' => (is => 'rw', lazy => 1, builder => '_build_group');

sub _build_group
{
  my ($self) = @_;

  my $group = [];
  foreach my $item (@{$self->NODEDATA->{group} || []})
  {
    push @{$group}, $self->APP->node_by_id($item);
  }

  return $group;
}

sub _build_flatgroup
{
  my ($self) = @_;

  my $seen = {};
  my $group = [];

  return $self->_flatten($self->group, {});
}

sub _flatten
{
  my ($self, $group, $seen) = @_;

  my $output = [];

  foreach my $n (@{$group})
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

sub group_remove
{
  my ($self, $items_to_remove, $user) = @_;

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

sub group_add
{
  my ($self, $items_to_add, $user) = @_;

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

sub _group_changed
{
  my ($self, $NODE) = @_;
  $self->{NODEDATA} = $NODE;
  $self->group($self->_build_group);
  return $self;
}

1;
