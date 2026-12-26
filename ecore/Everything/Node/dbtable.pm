package Everything::Node::dbtable;
use Moose;
extends 'Everything::Node';

# The node describes a table of the same name
sub created
{
  my ($self) = @_;
  $self->DB->createNodeTable($self->title);
  return;
}

__PACKAGE__->meta->make_immutable;
1;
