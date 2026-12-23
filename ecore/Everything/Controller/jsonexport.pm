package Everything::Controller::jsonexport;

use Moose;
extends 'Everything::Controller';

=head1 NAME

Everything::Controller::jsonexport - Controller for jsonexport node type

=head1 DESCRIPTION

Handles routing for JSON export endpoints. Similar to ticker controller,
routes to Page classes based on node title.

=head1 METHODS

=head2 require_module($module)

Dynamically loads a Perl module.

=cut

sub require_module
{
  my ($module) = @_;
  (my $file = $module) =~ s|::|/|g;
  require "$file.pm";
  return 1;
}

=head2 display($REQUEST, $node)

Routes to the appropriate Page class for this jsonexport node.

=cut

sub display
{
  my ($self, $REQUEST, $node) = @_;

  # Convert node title to page class name
  my $page_name = $node->title;
  $page_name =~ s/[\s\-]/_/g;
  $page_name =~ s/[^A-Za-z0-9]/_/g;
  $page_name = lc($page_name);

  if($page_name =~ /^\d+$/)
  {
    $page_name = "jsonexport_$page_name";
  }

  # Load and instantiate the Page class
  my $page_class = "Everything::Page::$page_name";
  my $loaded = eval {
    require_module($page_class);
    1;
  };
  if (!$loaded)
  {
    return [$self->HTTP_NOT_FOUND, "JSON export page class not found"];
  }

  my $page = $page_class->new();
  return $page->display($REQUEST, $node);
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Controller>, L<Everything::Page>

=cut
