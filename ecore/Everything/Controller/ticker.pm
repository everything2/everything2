package Everything::Controller::ticker;

use Moose;
extends 'Everything::Controller';

sub require_module
{
  my ($module) = @_;
  (my $file = $module) =~ s|::|/|g;
  require "$file.pm";
  return 1;
}

sub display
{
  my ($self, $REQUEST, $node) = @_;

  # Convert ticker title to page class name
  my $page_name = $node->title;
  $page_name =~ s/[\s-]/_/g;
  $page_name =~ s/[^A-Za-z0-9]/_/g;
  $page_name = lc($page_name);

  if($page_name =~ /^\d+$/)
  {
    $page_name = "ticker_$page_name";
  }

  # Load and instantiate the Page class
  my $page_class = "Everything::Page::$page_name";
  my $loaded = eval {
    require_module($page_class);
    1;
  };
  if (!$loaded)
  {
    return [$self->HTTP_NOT_FOUND, "Ticker page class not found"];
  }

  my $page = $page_class->new();
  return $page->display($REQUEST, $node);
}

__PACKAGE__->meta->make_immutable;
1;
