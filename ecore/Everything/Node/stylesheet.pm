package Everything::Node::stylesheet;
use Moose;

extends 'Everything::Node';
with 'Everything::Node::helper::s3';

has 'media_extension' => (isa => 'Str', is => 'ro', default => 'css');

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

__PACKAGE__->meta->make_immutable;
1;
