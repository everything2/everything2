use Object::Pad;

class Everything::DataStash::frontpagenews :isa(Everything::DataStash);

use namespace::autoclean;

sub interval { return 60 }

sub generate
{
  my ($this) = @_;

  my $news = $this->APP->node_by_name('News', 'usergroup');
  my $posts = $news && $this->DB->{dbh}->selectall_arrayref('SELECT weblog_id, to_node, linkedby_user, linkedtime FROM weblog
    WHERE weblog_id = ? AND removedby_user = 0 ORDER BY linkedtime DESC LIMIT 5', { Slice => {} }, $news->node_id);

  return $this->SUPER::generate($posts || undef);
}

1;
