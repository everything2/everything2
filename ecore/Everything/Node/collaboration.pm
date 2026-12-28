use Object::Pad;

class Everything::Node::collaboration :isa(Everything::Node::document);

# Members (the collaboration's approved list), editors and admins can work on a
# collaboration. Anyone can read one that has been made public.
sub can_access
{
  my ($self, $user) = @_;

  return $user->is_editor || $user->has_role($self) ? 1 : 0;
}

sub can_read_node
{
  my ($self, $user) = @_;
  return 1 if $self->NODEDATA->{public};
  return $self->can_access($user);
}

1;
