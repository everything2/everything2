use Object::Pad;

class Everything::Node::dbtable :isa(Everything::Node);

# The node describes a table of the same name
sub created
{
  my ($self) = @_;
  $self->DB->createNodeTable($self->title);
  return;
}

1;
