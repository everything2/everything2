package Everything::DataStash::editing_e2nodes_with_duplicate_titles;

use Moose;
use namespace::autoclean;
extends 'Everything::DataStash';

has '+interval' => (default => 86400); #24h
has '+lengthy' => (default => 1);


# E2nodes with the same title, or titles that differ only in case. The database also ignores
# accents when it compares titles, and those are different titles, so they're told apart here.
sub generate
{
  my ($this) = @_;
  my $csr = $this->DB->sqlSelectMany("n.node_id, n.title",
    "node n JOIN (SELECT title FROM node WHERE type_nodetype=116 GROUP BY title HAVING COUNT(*) > 1) d ON d.title=n.title",
    "n.type_nodetype=116", "ORDER BY n.title, n.node_id");

  my (@titles, %nodes);
  while (my ($node_id, $title) = $csr->fetchrow_array)
  {
    my $key = lc $title;
    push @titles, $key unless $nodes{$key};
    push @{$nodes{$key}}, $node_id;
  }

  my $outdata = [ map { @{$nodes{$_}} > 1 ? @{$nodes{$_}} : () } @titles ];

  return $this->SUPER::generate($outdata);
}


__PACKAGE__->meta->make_immutable;
1;
