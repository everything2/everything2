use Object::Pad;

class Everything::Node::node_forward :isa(Everything::Node);

sub created
{
  my ($self, $user) = @_;
  $self->give_to('Content Editors');
  $self->add_note('Created by ['.$user->title.'[user]]');
  return;
}

1;
