use Object::Pad;

class Everything::DataStash::randomnodes :isa(Everything::DataStash);

use namespace::autoclean;
use Everything::Node::e2node ();

sub interval { return 60 }

sub generate
{
  my ($this) = @_;

  return $this->SUPER::generate(Everything::Node::e2node->random(12));
}

1;
