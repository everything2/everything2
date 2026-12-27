use Object::Pad;

class Everything::DataStash::editing_null_node_titles :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 86400 } #24h
sub lengthy { return 1 }

sub generate
{
  my ($this) = @_;
  my $csr = $this->DB->sqlSelectMany("node_id","node","title is null or title = ''");

  my $outdata = [];
  while (my $row = $csr->fetchrow_arrayref)
  {
    push @$outdata, $row->[0];
  }

  return $this->SUPER::generate($outdata);
}

1;
