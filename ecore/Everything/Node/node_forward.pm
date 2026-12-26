package Everything::Node::node_forward;
use Moose;
extends 'Everything::Node';

sub created
{
  my ($self, $user) = @_;
  $self->give_to('Content Editors');
  $self->APP->add_nodenote($self->NODEDATA, 'Created by ['.$user->title.'[user]]');
  return;
}

__PACKAGE__->meta->make_immutable;
1;
