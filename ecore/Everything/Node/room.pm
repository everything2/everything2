package Everything::Node::room;
use Moose;
extends 'Everything::Node';

# Rooms belong to the admins, whoever makes them
sub created
{
  my ($self) = @_;
  return $self->give_to('gods');
}

__PACKAGE__->meta->make_immutable;
1;
