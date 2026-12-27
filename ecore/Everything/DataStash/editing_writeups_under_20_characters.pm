use Object::Pad;

class Everything::DataStash::editing_writeups_under_20_characters :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 86400 } #24h
sub lengthy { return 1 }

sub generate
{
  my ($this) = @_;
  my $csr = $this->DB->sqlSelectMany("node_id","node left join document on node.node_id=document.document_id","LENGTH(doctext) < 20 and type_nodetype=".$this->DB->getType("writeup")->{node_id});

  my $outdata = [];
  while(my $row = $csr->fetchrow_arrayref)
  {
    push @$outdata, $row->[0];
  }

  return $this->SUPER::generate($outdata);
}

1;
