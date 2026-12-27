use Object::Pad;

class Everything::Node::null;

use Carp ();
use overload '%{}' => sub { Carp::carp('A missing node was used as a hash'); return {} }, fallback => 1;

sub is_null
{
  return 1;
}

sub uri_safe_title
{
  return "(no title)"
}

sub title
{
  return "(no title)"
}

1;
