use Object::Pad;

class Everything::DataStash::frontpagenews :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 60 }

sub generate
{
  my ($this) = @_;

  my $frontpage_superdoc = $this->DB->getNode("News", "usergroup");
  my $weblog_entries = $this->APP->fetch_weblog($frontpage_superdoc, 5);

  return $this->SUPER::generate($weblog_entries);
}

1;
