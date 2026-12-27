use Object::Pad;

class Everything::Node::room :isa(Everything::Node);

# Rooms belong to the admins, whoever makes them
sub created
{
  my ($self) = @_;
  return $self->give_to('gods');
}

1;
