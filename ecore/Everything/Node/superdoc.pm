use Object::Pad;

class Everything::Node::superdoc :isa(Everything::Node::document);

# A page of the site. Its title picks what's on it, and its type says who may see it: the other types of page
# (restricted_superdoc, fullpage and so on) inherit this.

# "Do You C! What I C?" is do_you_c_what_i_c: an Everything::Page class or an entry in Everything::PureGates
sub page_name
{
  my ($self) = @_;
  return lc($self->title) =~ s/[\s\/:?'\-!._]+/_/gr =~ s/_$//r;
}

1;
