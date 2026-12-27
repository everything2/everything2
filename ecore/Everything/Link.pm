use Object::Pad;

class Everything::Link;

use Everything::Globals;

# A row of the links table, and the nodes it names

field $LINKDATA :param :reader;
field $to;
field $from;
field $linktype;

sub BUILDARGS { my ($class, $row) = @_; return (LINKDATA => $row) }

method to { return $to //= $self->APP->node_by_id($LINKDATA->{to_node}) }
method from { return $from //= $self->APP->node_by_id($LINKDATA->{from_node}) }
method linktype { return $linktype //= $self->APP->node_by_id($LINKDATA->{linktype}) }

sub food
{
  my ($self) = @_;
  return $self->LINKDATA->{food};
}

sub hits
{
  my ($self) = @_;
  return $self->LINKDATA->{hits};
}

1;
