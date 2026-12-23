package Everything::Node::document;

use Moose;
extends 'Everything::Node';

override 'json_display' => sub
{
  my ($self) = @_;

  my $values = super();
  if(defined($self->doctext))
  {
      $values->{doctext} = $self->doctext;
  }

  return $values;
};

sub doctext
{
  my ($self) = @_;
  return $self->NODEDATA->{doctext};
}

# Who edits it on its page and through /api/documents: editors, and whoever wrote it
sub can_edit
{
  my ($self, $user) = @_;
  return 0 if $user->is_guest;
  return ($user->is_editor || $self->author_user == $user->node_id) ? 1 : 0;
}

sub field_whitelist
{
  my ($self, $user) = @_;

  return ["doctext"];
}

__PACKAGE__->meta->make_immutable;
1;
