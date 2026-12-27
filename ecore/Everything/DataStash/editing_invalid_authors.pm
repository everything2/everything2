use Object::Pad;

class Everything::DataStash::editing_invalid_authors :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 86400 } #24h
sub lengthy { return 1 }

sub generate
{
  my ($this) = @_;
  my $csr = $this->DB->sqlSelectMany("n.node_id","node n","NOT EXISTS (SELECT node_id from node where node_id=n.author_user)");

  my $outdata = [];
  while (my $row = $csr->fetchrow_arrayref)
  {
    push @$outdata, $row->[0];
  }

  return $this->SUPER::generate($outdata);
}

1;
