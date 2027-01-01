use Object::Pad;

class Everything::API::chatter :isa(Everything::API);

use namespace::autoclean;
use Everything::Chat;
use Everything::Guard;

## no critic (ProhibitBuiltinHomonyms)

sub routes
{
  return {
  'POST /create'    => 'create',
  'GET /'           => 'get_all',
  'POST /clear'     => 'clear',
  'POST /clear_all' => 'clear_all'
  }
}

sub get_all
{
  my ($self, $REQUEST) = @_;

  my $limit = $REQUEST->cgi->param("limit");
  $limit = ($limit // '') =~ /\A\d{1,9}\z/ ? int($limit) : 30;

  my $offset = $REQUEST->cgi->param("offset");
  $offset = ($offset // '') =~ /\A\d{1,9}\z/ ? int($offset) : 0;

  my $room = $REQUEST->cgi->param("room");
  $room = ($room // '') =~ /\A\d{1,10}\z/ ? int($room) : 0;

  my $since = $REQUEST->cgi->param("since") || undef;

  # A room's chatter is for people who can be in it: the room you're in (even if that room has
  # since been deleted, e.g. by old-room cleanup), or one you could enter.
  if ($room) {
    unless ( int($REQUEST->user->in_room // 0) == $room ) {
      my $room_node = $self->DB->getNodeById($room);
      my $allowed = $room_node && $room_node->{type}{title} eq 'room'
        && $self->APP->get_blessed_node($room_node)->admits($REQUEST->user);
      return [$self->HTTP_OK, []] unless $allowed;
    }
  }

  my %want = (
    limit => $limit,
    offset => $offset,
    room => $room,
    since => $since,
    viewer => $REQUEST->user
  );

  return [$self->HTTP_OK, Everything::Chat->recent(%want)];
}

sub create
{
  my ($self, $REQUEST) = @_;

  my $data = $REQUEST->JSON_POSTDATA;

  unless(defined $data->{message} && !ref $data->{message} && length $data->{message})
  {
    $self->devLog("Can't send chatter due to blank message text. Sending BAD REQUEST");
    return [$self->HTTP_BAD_REQUEST, {error => "Message text is required"}];
  }

  my $result = Everything::Chat->new(user => $REQUEST->user)->run($data->{message}) || { success => 0 };
  unless ($result->{success})
  {
    my $error = $result->{error} || 'Message not posted';
    $self->devLog("Message not posted: $error");
    return [$self->HTTP_OK, {success => 0, error => $error}];
  }

  my $response = {success => 1, chatter => Everything::Chat->recent(limit => 1, viewer => $REQUEST->user)};

  # They have a new private message (/help, say); part of a usergroup is ignoring them; what a macro did
  $response->{poll_messages} = 1 if $result->{poll_messages};
  $response->{$_} = $result->{$_} foreach grep { $result->{$_} } qw(warning info);

  # /chatteroff and /chatteron: the new state, so the chatterbox updates without a reload
  $response->{public_chatter_off} = $result->{public_chatter_off} ? 1 : 0
    if exists $result->{public_chatter_off};

  return [$self->HTTP_OK, $response];
}

# Flush public chatter. Body: { scope => 'room' | 'all' } (defaults to 'room').
#   room -> a chanop clears their CURRENT room (room taken server-side, not from
#           the client); all -> an admin clears every room. SECLOG_CATBOX_FLUSH
#   is written on success. Backs /flushchatter and /flushallchatter.
sub clear
{
  my ($self, $REQUEST) = @_;

  my $data  = $REQUEST->JSON_POSTDATA || {};
  my $scope = (defined $data->{scope} && $data->{scope} eq 'all') ? 'all' : 'room';

  my $result = Everything::Chat->clear($REQUEST->user, $scope);
  unless($result->{success})
  {
    $self->devLog("chatter clear ($scope) denied: $result->{error}");
    return [$self->HTTP_FORBIDDEN, {error => $result->{error}}];
  }

  $self->devLog("Flushed chatter (scope=$result->{scope}, deleted=$result->{deleted})");
  return [$self->HTTP_OK, {success => 1, deleted => int($result->{deleted}), scope => $result->{scope}}];
}

# Back-compat alias for the legacy /clearchatter client command: clear all rooms.
sub clear_all
{
  my ($self, $REQUEST) = @_;

  my $result = Everything::Chat->clear($REQUEST->user, 'all');
  unless($result->{success})
  {
    return [$self->HTTP_FORBIDDEN, {error => $result->{error}}];
  }

  return [$self->HTTP_OK, {success => 1, deleted => int($result->{deleted}), scope => 'all'}];
}

guard NoGuest => qw(get_all create);
guard NoGuest => qw(clear clear_all);

# Spends from the member's own balances: one at a time, from fresh values
guard one_at_a_time => qw(create);

1;
