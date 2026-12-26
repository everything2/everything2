package Everything::API::messageignores;

use Moose;
use namespace::autoclean;
extends 'Everything::API';
with 'Everything::Form::username';

## no critic (ProhibitBuiltinHomonyms)

sub routes
{ 
  return {
  ":id/action/delete" => "delete(:id)",
  "create" => "create",
  "lists" => "lists",
  "/" => "get_all",
  "/:id" => "get_single(:id)"
  }
}

sub get_all
{
  my ($self, $REQUEST) = @_;

  return [$self->HTTP_OK, $REQUEST->user->message_ignores];
}

# GET /api/messageignores/lists?username=<name> -- who a member ignores, and who ignores them. Your
# own lists; admins and chanops can ask for someone else's (state is no_such_user when there's
# nobody by that name, along with their own).
sub lists
{
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  return [$self->HTTP_OK, {success => 0, error => 'Login required'}] if $user->is_guest;

  my $asked = ($user->is_admin || $user->is_chanop) ? $self->validate_username($REQUEST) : {};
  my $for_user = $asked->{result} || $user;

  return [$self->HTTP_OK, {
    success => 1,
    for_user => { node_id => int($for_user->node_id), title => $for_user->title },
    state => $asked->{error},
    ignoring_messages_from => $for_user->ignoring_messages_from(1),
    messages_ignored_by => $for_user->messages_ignored_by(1),
  }];
}

sub create
{
  my ($self, $REQUEST) = @_;

  my $data = $REQUEST->JSON_POSTDATA;

  if($data->{ignore} && !ref $data->{ignore})
  {
    # By name: a usergroup first, then a user. Pass on the id, not the node (#4665).
    my $target = $self->DB->getNode($data->{ignore},"usergroup") ||
      $self->DB->getNode($data->{ignore},"user");
    $data->{ignore_id} = $target ? $target->{node_id} : 0;
  }

  # Only what can send a message can be ignored: a user or a usergroup
  my $ignore_id = $self->as_id($data->{ignore_id});
  my $ignored = $ignore_id ? $self->DB->getNodeById($ignore_id) : undef;
  if(ref $ignored && $ignored->{type}{title} =~ /\A(?:user|usergroup)\z/)
  {
    return [$self->HTTP_OK, $REQUEST->user->set_message_ignore($ignored->{node_id}, 1)];
  }else{
    return [$self->HTTP_BAD_REQUEST];
  }

  return [$self->HTTP_OK];
}

sub get_single
{
  my ($self, $REQUEST, $id) = @_;

  my $ignore = $REQUEST->user->is_ignoring_messages(int($id));
  if($ignore)
  {
    return [$self->HTTP_OK, $ignore];
  }else{
    return [$self->HTTP_NOT_FOUND];
  }
}

sub delete
{
  my ($self, $REQUEST, $id) = @_;

  return [$self->HTTP_OK, $REQUEST->user->set_message_ignore(int($id),0)];
}

around ['get_all','create','get_single','delete'] => \&Everything::API::unauthorized_if_guest;
__PACKAGE__->meta->make_immutable;
1;
