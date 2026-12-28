use Object::Pad;

class Everything::API::chatroom :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;
use Everything::Node::room;

sub routes
{
  return {
    'change_room' => 'change_room',
    'go_outside' => 'go_outside',
    'set_cloaked' => 'set_cloaked',
    'create_room' => 'create_room',
    'may_create_room' => 'may_create_room',
    'lock_room' => 'lock_room',
    'rooms' => 'list_rooms',
    '/' => 'get_other_users',
  }
}

sub get_other_users {
  my ($self, $REQUEST) = @_;

  my $USER = $REQUEST->user->NODEDATA;
  my $otherUsersData = $self->APP->buildOtherUsersData($USER);
  my $room = Everything::Node::room->name_and_topic($USER->{in_room} || 0);

  return [$self->HTTP_OK, { %$otherUsersData, room_name => $room->{roomName}, room_topic => $room->{roomTopic} }];
}

# Every room, by name. Public.
sub list_rooms {
  my ($self, $REQUEST) = @_;

  my $room_type = $self->DB->getNode('room', 'nodetype')
    or return [$self->HTTP_OK, { success => 0, error => 'Room nodetype not found' }];

  my $rooms = $self->DB->{dbh}->selectall_arrayref(
    'SELECT node_id, title FROM node WHERE type_nodetype = ?', { Slice => {} }, $room_type->{node_id});

  return [$self->HTTP_OK, {
    success => 1,
    rooms => [
      map { { node_id => int($_->{node_id}), title => $_->{title} } }
      sort { lc($a->{title}) cmp lc($b->{title}) } @$rooms
    ],
  }];
}

sub change_room {
  my ($self, $REQUEST) = @_;

  my $USER_BLESSED = $REQUEST->user;
  my $USER = $USER_BLESSED->NODEDATA;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Authorization: Must not be "everyone"
  if ($USER_BLESSED->title eq 'everyone') {
    return [$self->HTTP_FORBIDDEN, { error => 'This user cannot change rooms' }];
  }

  # Get POST data
  my $data = $REQUEST->JSON_POSTDATA;
  if (!$data) {
    return [$self->HTTP_BAD_REQUEST, { error => 'Request body is required' }];
  }

  # Get room_id from POST data
  my $room_id = $data->{room_id};

  # Validate room_id is provided
  unless (defined $room_id) {
    return [$self->HTTP_BAD_REQUEST, { error => 'room_id is required' }];
  }

  # room_id 0 means "outside" - no node needed
  my $room_node = undef;
  if ($room_id) {
    my $id = $self->as_id($room_id);
    $room_node = $id ? $DB->getNodeById($id) : undef;
    unless ($room_node && $room_node->{type}{title} eq 'room') {
      return [$self->HTTP_NOT_FOUND, { error => 'Room not found' }];
    }
  }

  # Check if user is suspended from changing rooms
  if (my $message = $self->_locked_here($USER)) {
    return [$self->HTTP_FORBIDDEN, { error => $message }];
  }

  # Check if user can enter the room
  if ($room_node) {
    unless ($APP->get_blessed_node($room_node)->admits($USER_BLESSED)) {
      return [$self->HTTP_FORBIDDEN, { error => 'You cannot enter this room' }];
    }
  }

  # Change the room
  $USER_BLESSED->change_room($room_node ? $room_node->{node_id} : 0);

  # Get room data (name and topic)
  my $room_data = Everything::Node::room->name_and_topic($room_id);

  # Return success with new room info and full otherUsersData
  my $new_room_title = $room_node ? $room_node->{title} : 'outside';
  my $otherUsersData = $APP->buildOtherUsersData($USER);

  return [$self->HTTP_OK, {
    success => 1,
    message => 'Changed to room: ' . $new_room_title,
    room_id => int($room_id),
    room_title => $new_room_title,
    room_name => $room_data->{roomName},
    room_topic => $room_data->{roomTopic},
    otherUsersData => $otherUsersData
  }];
}

# What to tell someone suspended from changing rooms; nothing for anyone else
sub _locked_here {
  my ($self, $USER) = @_;

  my $suspension = $self->APP->isSuspended($USER, 'changeroom') or return;
  return 'You are locked here indefinitely' unless $suspension->{ends} && $self->APP->convertDateToEpoch($suspension->{ends});
  my $seconds = $self->APP->convertDateToEpoch($suspension->{ends}) - time();
  return "You are locked here for $seconds seconds";
}

# POST /api/chatroom/go_outside -- what opening Go Outside does. Someone with a lockedin time still to
# run stays where they are, unless they're an editor or a chanop.
sub go_outside {
  my ($self, $REQUEST) = @_;
  my $APP = $self->APP;
  my $user = $REQUEST->user;

  return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;
  return [$self->HTTP_OK, { success => 0, error => 'POST only' }] unless uc($REQUEST->request_method) eq 'POST';

  my $USER = $user->NODEDATA;
  my $locked_in = $APP->getVars($USER)->{lockedin} || 0;
  if ($locked_in > time && !$user->is_editor && !$user->is_chanop) {
    my $minutes = int(($locked_in - time) / 60 + 0.5);
    return [$self->HTTP_OK, {
      success => 0,
      locked_in => 1,
      remaining_time => $minutes,
      error => "You cannot change rooms for $minutes minutes."
    }];
  }

  if (my $message = $self->_locked_here($USER)) {
    return [$self->HTTP_OK, { success => 0, locked_in => 1, error => $message }];
  }

  $user->change_room(0);

  my $room = Everything::Node::room->name_and_topic($USER->{in_room});
  return [$self->HTTP_OK, {
    success => 1,
    room_name => $room->{roomName},
    room_topic => $room->{roomTopic},
    otherUsersData => $APP->buildOtherUsersData($USER)
  }];
}

sub set_cloaked {
  my ($self, $REQUEST) = @_;

  my $USER_BLESSED = $REQUEST->user;
  my $USER = $USER_BLESSED->NODEDATA;
  my $APP = $self->APP;

  # Get POST data
  my $data = $REQUEST->JSON_POSTDATA;
  if (!$data) {
    return [$self->HTTP_BAD_REQUEST, { error => 'Request body is required' }];
  }

  # Get cloaked status from POST data
  my $cloaked = $data->{cloaked};

  unless (defined $cloaked) {
    return [$self->HTTP_BAD_REQUEST, { error => 'cloaked parameter is required' }];
  }

  # Cloaking takes permission; uncloaking doesn't, so a member who has lost the
  # ability to cloak can still become visible again (guests never get here).
  if ($cloaked && !$APP->userCanCloak($USER)) {
    return [$self->HTTP_FORBIDDEN, { error => 'You do not have permission to cloak' }];
  }

  # Set cloak status
  my $VARS = $APP->getVars($USER);
  if ($cloaked) {
    $APP->cloak($USER, $VARS);
  } else {
    $APP->uncloak($USER, $VARS);
  }
  # Save vars to persist cloak status across page loads
  Everything::setVars($USER, $VARS);

  # Get updated otherUsersData after cloak status change
  my $otherUsersData = $APP->buildOtherUsersData($USER);

  return [$self->HTTP_OK, {
    success => 1,
    message => $cloaked ? 'You are now cloaked' : 'You are now visible',
    cloaked => $cloaked ? 1 : 0,
    otherUsersData => $otherUsersData
  }];
}

# GET /api/chatroom/may_create_room -- whether the member asking could, for the Create Room page.
sub may_create_room {
  my ($self, $REQUEST) = @_;
  my $APP = $self->APP;

  return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

  my $USER = $REQUEST->user->NODEDATA;
  my $level = $APP->getLevel($USER);
  my $required = $self->CONF->create_room_level || 0;
  return [$self->HTTP_OK, {
    success => 1,
    can_create => ($level >= $required || $APP->isAdmin($USER) || $APP->isChanop($USER)) ? 1 : 0,
    is_suspended => $APP->isSuspended($USER, 'room') ? 1 : 0,
    required_level => int($required),
    user_level => int($level),
  }];
}

sub create_room {
  my ($self, $REQUEST) = @_;

  my $USER_BLESSED = $REQUEST->user;
  my $USER = $USER_BLESSED->NODEDATA;
  my $APP = $self->APP;
  my $DB = $self->DB;
  my $CONF = $self->CONF;

  # Authorization: Must not be "everyone"
  if ($USER_BLESSED->title eq 'everyone') {
    return [$self->HTTP_FORBIDDEN, { error => 'This user cannot create rooms' }];
  }

  # Check level requirement
  my $required_level = $CONF->create_room_level || 0;

  # Use blessed node methods
  if ($USER_BLESSED->level < $required_level && !$USER_BLESSED->is_admin && !$USER_BLESSED->is_chanop) {
    return [$self->HTTP_FORBIDDEN, { error => 'Too young, my friend. You need level ' . $required_level . ' to create rooms.' }];
  }

  # Check if suspended from creating rooms
  if ($APP->isSuspended($USER, 'room')) {
    return [$self->HTTP_FORBIDDEN, { error => 'You have been suspended from creating new rooms' }];
  }

  # Get POST data
  my $data = $REQUEST->JSON_POSTDATA;
  if (!$data) {
    return [$self->HTTP_BAD_REQUEST, { error => 'Request body is required' }];
  }

  # Get room title from POST data
  my $room_title = $data->{room_title};

  unless ($room_title && $room_title =~ /\S/) {
    return [$self->HTTP_BAD_REQUEST, { error => 'room_title is required and cannot be empty' }];
  }

  # Trim whitespace
  $room_title =~ s/^\s+|\s+$//g;

  # Safety check: Prevent creating rooms with reserved names
  my $lowercase_title = lc($room_title);
  if ($lowercase_title eq 'outside' || $lowercase_title eq 'go outside') {
    return [$self->HTTP_BAD_REQUEST, { error => 'This room name is reserved and cannot be used' }];
  }

  # Validate room title length (80 chars like original form)
  if (length($room_title) > 80) {
    return [$self->HTTP_BAD_REQUEST, { error => 'Room title must be 80 characters or less' }];
  }

  # Get optional room description
  my $room_doctext = $data->{room_doctext} || '';

  # Check if room already exists (case-sensitive check)
  my $existing = $DB->getNode($room_title, 'room');
  if ($existing) {
    # If user is already in this room, give a more specific error
    my $current_room_id = $USER->{in_room} || 0;
    if ($current_room_id == $existing->{node_id}) {
      return [$self->HTTP_OK, { error => 'You are already in this room' }];
    }
    return [$self->HTTP_OK, { error => 'A room with this title already exists' }];
  }

  # Create the room node
  my $room_type = $DB->getType('room');
  unless ($room_type) {
    return [$self->HTTP_INTERNAL_SERVER_ERROR, { error => 'Room nodetype not found' }];
  }

  # insertNode signature: ($title, $TYPE, $USER, $NODEDATA, $skip_maintenance)
  my $room_node_id = $DB->insertNode($room_title, $room_type, $USER, {
    roomlocked => 0,
    doctext => $room_doctext,
  }, 'skip maintenance');

  unless ($room_node_id) {
    return [$self->HTTP_INTERNAL_SERVER_ERROR, { error => 'Failed to create room' }];
  }

  # Double-check that we actually created a new room and didn't get an existing one
  my $room_node = $DB->getNodeById($room_node_id);
  unless ($room_node) {
    return [$self->HTTP_INTERNAL_SERVER_ERROR, { error => 'Failed to create room' }];
  }

  # Verify the author is the current user (meaning we just created it)
  if ($room_node->{author_user} != $USER->{node_id}) {
    # This room was created by someone else - we got back an existing room
    return [$self->HTTP_OK, { error => 'A room with this title already exists' }];
  }

  # Move user to the new room
  $REQUEST->user->change_room($room_node->{node_id});

  # Get room data (name and topic)
  my $room_data = Everything::Node::room->name_and_topic($room_node->{node_id});

  # Get updated otherUsersData after room creation and change
  my $otherUsersData = $APP->buildOtherUsersData($USER);

  # Return success
  return [$self->HTTP_OK, {
    success => 1,
    message => 'Room created successfully',
    room_id => int($room_node->{node_id}),
    room_title => $room_node->{title},
    room_name => $room_data->{roomName},
    room_topic => $room_data->{roomTopic},
    otherUsersData => $otherUsersData
  }];
}

# Lock or unlock a chat room (admin only). Body: { room_id, locked: 0|1 }.
# Sets roomdata.roomlocked, which Everything::Node::room::admits enforces
# (non-admins are blocked from a locked room; admins always pass). Replaces the
# legacy ?roomlocked= page mutation in Controller::room and the dead `lockroom`
# opcode (which toggled an unused `criteria` field the check never read).
sub lock_room {
  my ($self, $REQUEST) = @_;

  my $USER_BLESSED = $REQUEST->user;
  unless ($USER_BLESSED->is_admin) {
    return [$self->HTTP_FORBIDDEN, { error => 'Administrator access required' }];
  }

  my $data = $REQUEST->JSON_POSTDATA || {};
  my $room_id = $self->as_id($data->{room_id});
  unless ($room_id) {
    return [$self->HTTP_BAD_REQUEST, { error => 'room_id is required' }];
  }

  my $room = $self->DB->getNodeById($room_id);
  unless ($room && ref($room->{type}) eq 'HASH' && $room->{type}{title} eq 'room') {
    return [$self->HTTP_NOT_FOUND, { error => 'Room not found' }];
  }

  my $locked = $data->{locked} ? 1 : 0;
  $room->{roomlocked} = $locked;
  $self->DB->updateNode($room, -1);

  return [$self->HTTP_OK, { success => 1, room_id => $room_id, roomlocked => $locked }];
}

guard NoGuest => qw(get_other_users change_room set_cloaked create_room lock_room);


1;
