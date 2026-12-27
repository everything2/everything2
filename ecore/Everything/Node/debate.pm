use Object::Pad;

class Everything::Node::debate :isa(Everything::Node::debatecomment);

# A debate is the root of a discussion and follows the same access rule as its comments.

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

1;
