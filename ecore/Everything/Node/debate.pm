package Everything::Node::debate;
use Moose;
# A debate is the root of a discussion and follows the same access rule as its comments.
extends 'Everything::Node::debatecomment';

# A discussion is its own first comment; the listing groups by this
sub created
{
  my ($self) = @_;
  my $NODE = $self->NODEDATA;
  return if $NODE->{root_debatecomment} == $self->node_id;
  $NODE->{root_debatecomment} = $self->node_id;
  $self->DB->updateNode($NODE, -1);
  return;
}

__PACKAGE__->meta->make_immutable;
1;
