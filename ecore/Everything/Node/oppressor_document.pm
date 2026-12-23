package Everything::Node::oppressor_document;
use Moose;
extends 'Everything::Node::document';

# Editors only, whoever wrote it
override 'can_edit' => sub {
  my ($self, $user) = @_;
  return $user->is_editor ? 1 : 0;
};

__PACKAGE__->meta->make_immutable;
1;
