use Object::Pad;

class Everything::API::notifications :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;

## no critic (ProhibitBuiltinHomonyms)

sub routes
{
  return {
    'GET /'         => 'get_all',
    'POST /dismiss' => 'dismiss'
  }
}

sub get_all
{
  my ($self, $REQUEST) = @_;

  return [$self->HTTP_OK, {
    notifications => $REQUEST->user->notifications,
    showSettings => $REQUEST->user->VARS->{settings} ? 0 : 1
  }];
}

sub dismiss
{
  my ($self, $REQUEST) = @_;

  my $data = $REQUEST->JSON_POSTDATA;
  my $notified_id = $data->{notified_id};

  unless($notified_id && $notified_id =~ /^\d+$/)
  {
    $self->devLog("Invalid notified_id. Sending BAD REQUEST");
    return [$self->HTTP_BAD_REQUEST, {error => "Valid notified_id is required"}];
  }

  my $user = $REQUEST->user;
  my $dismissed = $user->dismiss_notification($notified_id);
  if (!defined $dismissed)
  {
    $self->devLog("Notification $notified_id not found. Sending NOT FOUND");
    return [$self->HTTP_NOT_FOUND, {error => "Notification not found"}];
  }
  if (!$dismissed)
  {
    $self->devLog('User ' . $user->node_id . " can't dismiss notification $notified_id: it isn't theirs. Sending FORBIDDEN");
    return [$self->HTTP_FORBIDDEN, {error => "Cannot dismiss another user's notification"}];
  }

  return [$self->HTTP_OK, {
    success => 1,
    notified_id => int($notified_id),
    notifications => $user->notifications
  }];
}

guard NoGuest => qw(get_all dismiss);

1;
