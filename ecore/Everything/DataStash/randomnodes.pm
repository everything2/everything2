use Object::Pad;

class Everything::DataStash::randomnodes :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 60 }

sub generate
{
  my ($this) = @_;

  my $randomnodes = [];

  foreach my $N (@{$this->APP->getRandomNodesMany(12)})
  {
    push @$randomnodes, {"node_id" => $N->{node_id}, "title" => $N->{title}};
  }

  return $this->SUPER::generate($randomnodes);
}

1;
