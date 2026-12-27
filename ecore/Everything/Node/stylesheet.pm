use Object::Pad;

class Everything::Node::stylesheet :isa(Everything::Node) :does(Everything::Node::helper::s3);

sub media_extension { return 'css' }

# Stylesheets that aren't themes a member can use: the parts every page has, and two nodes that
# never got a CSS file (#4672)
my %NOT_A_THEME = map { $_ => 1 } ('basesheet', 'print', 'ResponsiveBase', 'Responsive2');

sub not_themes
{
  my @titles = sort keys %NOT_A_THEME;
  return @titles;
}

sub is_theme
{
  my ($self) = @_;
  return !$NOT_A_THEME{$self->title};
}

sub supported
{
  my ($self) = @_;
  return $self->APP->getParameter($self->NODEDATA, "supported_sheet");
}

1;
