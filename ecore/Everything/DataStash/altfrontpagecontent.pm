use Object::Pad;

class Everything::DataStash::altfrontpagecontent :isa(Everything::DataStash);

use List::Util qw(shuffle);
use namespace::autoclean;

sub interval { return 300 }

sub generate
{
  my ($this) = @_;

  my $repthreshholdlo = 3;
  my $maxage = "1 WEEK";
  my $pulllimit = 24;
  my $limit = 3;

  my $csr = $this->DB->sqlSelectMany(
    'writeup_id, parent_e2node,
    (select title from node where node_id=writeup.wrtype_writeuptype limit 1) as type_title,author_user,
    (select doctext from document where document_id=writeup.writeup_id limit 1) as doctext' ,
    'writeup LEFT JOIN node ON node_id=writeup_id' ,

    "reputation > 0
    AND publishtime > DATE_SUB(CURDATE(), INTERVAL $maxage)" ,
    "ORDER BY reputation DESC LIMIT $pulllimit");

  my $content = [];
  my $used = {};
  while (my $row = $csr->fetchrow_hashref()) {
    next if exists $used->{$$row{type_title}};
    $used->{$$row{type_title}}=1;
    push(@$content, $$row{writeup_id});
  }

  return $this->SUPER::generate([ grep { $_ } (shuffle @$content)[0 .. $limit - 1] ]);
}

1;
