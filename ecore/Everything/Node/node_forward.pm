use Object::Pad;

class Everything::Node::node_forward :isa(Everything::Node);

sub created
{
  my ($self, $user) = @_;
  $self->give_to('Content Editors');
  $self->add_note('Created by ['.$user->title.'[user]]');
  return;
}

# A target given as a title is stored as the e2node's id
sub on_save
{
  my ($self) = @_;
  my $target = $self->NODEDATA->{doctext} // '';
  return unless $target =~ /\D/;

  my $e2node = $self->DB->getNode($target, 'e2node') or return;
  $self->NODEDATA->{doctext} = $e2node->{node_id};
  $self->DB->updateNode($self->NODEDATA, -1);
  return;
}

1;
