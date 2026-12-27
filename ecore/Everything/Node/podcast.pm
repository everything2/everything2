use Object::Pad;

class Everything::Node::podcast :isa(Everything::Node);

# So that every podcaster can edit it
sub created
{
  my ($self, $user) = @_;
  $self->NODEDATA->{createdby_user} = $user->node_id;
  return $self->give_to('podpeople');
}

1;
