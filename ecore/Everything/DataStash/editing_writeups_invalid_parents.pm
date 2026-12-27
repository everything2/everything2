use Object::Pad;

class Everything::DataStash::editing_writeups_invalid_parents :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 86400 } #24h
sub lengthy { return 1 }

sub generate
{
  my ($this) = @_;
  my $csr = $this->DB->sqlSelectMany("n.node_id","node n left join writeup w on n.node_id=w.writeup_id","n.type_nodetype=".$this->DB->getType("writeup")->{node_id}." and NOT EXISTS (SELECT node_id from node where node_id=w.parent_e2node)");

  my $outdata = [];
  while (my $row = $csr->fetchrow_arrayref)
  {
    push @$outdata, $row->[0];
  }

  return $this->SUPER::generate($outdata);
}

1;
