use Object::Pad;

class Everything::DataStash::editing_writeups_broken_titles :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 86400 } #24h
sub lengthy { return 1 }

sub generate
{
  my ($this) = @_;
  my $csr = $this->DB->sqlSelectMany("node_id","node","type_nodetype=".$this->DB->getType('writeup')->{node_id}." and title NOT LIKE '%(%'");

  my $outdata = [];
  while (my $row = $csr->fetchrow_arrayref)
  {
    push @$outdata, $row->[0];
  }

  return $this->SUPER::generate($outdata);
}

1;
