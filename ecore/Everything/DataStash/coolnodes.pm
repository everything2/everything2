use Object::Pad;

class Everything::DataStash::coolnodes :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 60 }

sub generate
{
  my ($this) = @_;

  # The 30 writeups with the most recent C!s, each once, by its latest. The newest C!s have more than 30 between them,
  # and reading only those takes the index on their time instead of every C! there is.
  my $cuss = $this->DB->getDatabaseHandle->prepare(
    'SELECT latest.*, author.title AS wu_author, parent_e2node AS parentNode, parent.title AS parentTitle, cooled AS writeupCooled
     FROM (SELECT coolwriteups_id, MAX(tstamp) AS latest_cool
           FROM (SELECT coolwriteups_id, tstamp FROM coolwriteups ORDER BY tstamp DESC LIMIT 1000) newest
           GROUP BY coolwriteups_id ORDER BY latest_cool DESC LIMIT 30) latest
     LEFT JOIN writeup ON writeup_id = coolwriteups_id
     LEFT JOIN node ON node.node_id = coolwriteups_id
     LEFT JOIN node author ON author.node_id = node.author_user
     LEFT JOIN node parent ON parent.node_id = parent_e2node
     ORDER BY latest_cool DESC');
  $cuss->execute;

  return $this->SUPER::generate($cuss->fetchall_arrayref({}));
}

1;
