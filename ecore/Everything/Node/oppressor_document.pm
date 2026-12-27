use Object::Pad;

class Everything::Node::oppressor_document :isa(Everything::Node::document);

# Editors only, whoever wrote it
sub can_edit {
  my ($self, $user) = @_;
  return $user->is_editor ? 1 : 0;
}

1;
