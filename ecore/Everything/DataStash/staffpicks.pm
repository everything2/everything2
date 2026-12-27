use Object::Pad;

class Everything::DataStash::staffpicks :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 60 }

sub generate
{
  my ($this) = @_;

  my $limit = 15;

  my $cuss = $this->DB->sqlSelectMany( 'from_node'
    , 'links JOIN node ON node.node_id = links.from_node'
    , "linktype = ".$this->DB->getId($this->DB->getNode('coollink','linktype'))
    . " AND node.type_nodetype = " . $this->DB->getId($this->DB->getNode('e2node','nodetype'))
    . " ORDER BY rand() LIMIT $limit"
  );

  my $links = [];
  foreach my $block(@{$cuss->fetchall_arrayref({})})
  {
    push @$links, $block->{from_node};
  }

  return $this->SUPER::generate($links);
}

1;
