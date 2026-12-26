package Everything::Node::podcast;
use Moose;
extends 'Everything::Node';

# So that every podcaster can edit it
sub created
{
  my ($self, $user) = @_;
  $self->NODEDATA->{createdby_user} = $user->node_id;
  return $self->give_to('podpeople');
}

__PACKAGE__->meta->make_immutable;
1;
