package Everything::Controller::page;

use Moose;
extends 'Everything::Controller';

use Everything::Page::_unimplemented;

# The display of every nodetype whose nodes are pages (superdoc and its relatives, fullpage): the
# node's title picks an Everything::Page module or an Everything::PureGates entry.

# Lazy-loaded fallback page for unimplemented pages
has '_unimplemented_page' => (
  is => 'ro',
  lazy => 1,
  builder => '_build_unimplemented_page'
);

sub _build_unimplemented_page {
  return Everything::Page::_unimplemented->new;
}

sub page_class
{
  my ($self, $node) = @_;
  return $self->PAGE_TABLE->{$self->title_to_page($node->title)} || $self->_unimplemented_page;
}

sub display
{
  my ($self, $REQUEST, $node) = @_;

  my $page = $self->page_class($node);
  my $permission = $page->check_permission($REQUEST, $node);
  return $self->refuse($permission) unless $permission->allowed;

  # A page that answers for itself (a feed, a redirect) returns the whole response
  my $output = $page->display($REQUEST, $node);
  return $output if ref($output) eq 'ARRAY';

  # buildNodeInfoStructure calls buildReactData on this same instance, so a page can carry state
  # from its display() to its buildReactData()
  $REQUEST->page_class_instance($page);

  my $shell_overrides = $page->can('shell_overrides') ? $page->shell_overrides : undef;
  return $self->render_react_page($REQUEST, $node, undef, %$output, shell_overrides => $shell_overrides);
}

# Whoever may not see the page may not see its node as xml either
sub xml
{
  my ($self, $REQUEST, $node) = @_;

  return $self->xml_not_readable unless $self->page_class($node)->check_permission($REQUEST, $node)->allowed;
  return $self->SUPER::xml($REQUEST, $node);
}

__PACKAGE__->meta->make_immutable();
1;
