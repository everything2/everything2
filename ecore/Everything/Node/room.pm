use Object::Pad;

class Everything::Node::room :isa(Everything::Node);

use Everything::Markup;
use POSIX ();
use Everything::Settings;

# "Outside" is where someone is when they're in no room. It has the id 0 and no node, so what works for
# it too is a class method that takes a room's id.

# Rooms with a rule about who may come in, by title. Any other room is open.
my %RULES = (
  'valhalla' => sub { return 0 },    # admins only

  'debriefing room' => sub {
    my ($user) = @_;
    return $user->has_role('chanop');
  },

  # 1000 or more writeups
  'm-noder washroom' => sub {
    my ($user) = @_;
    return $user->numwriteups >= 1000 ? 1 : 0;
  },

  # New members (up to level 3), and those who can help them
  'noders nursery' => sub {
    my ($user) = @_;
    return 1 if $user->is_editor;
    my $level = $user->level;
    return $level <= 3 || $level >= 6 ? 1 : 0;
  },
);

# Rooms belong to the admins, whoever makes them
sub created
{
  my ($self) = @_;
  return $self->give_to('gods');
}

# May this user come in? Admins may go anywhere, and only they may into a locked room.
sub admits
{
  my ($self, $user) = @_;

  return 1 if $user->is_admin;
  return 0 if $self->NODEDATA->{roomlocked};

  my $rule = $RULES{ lc($self->title // '') } or return 1;
  return $rule->($user);
}

# Somebody went in, so it isn't one to clear away (delete_unused)
sub used_today
{
  my ($self) = @_;
  my $today = POSIX::strftime('%Y-%m-%d', localtime);
  return if ($self->NODEDATA->{lastused_date} // '') eq $today;
  $self->NODEDATA->{lastused_date} = $today;
  return $self->DB->updateNode($self->NODEDATA, -1);
}

# The rooms this user may enter: the site's own, in their order, then the ones members made, and outside.
# [ { room_id, title } ]
sub open_to
{
  my ($class, $user) = @_;
  my $always = $class->DB->getNode('e2 rooms', 'nodegroup');
  my $made   = $class->DB->{dbh}->selectcol_arrayref('SELECT roomdata_id FROM roomdata ORDER BY roomdata_id');

  my (@open, %seen);
  foreach my $id (@{ $always && $always->{group} || [] }, @$made) {
    next if $seen{$id}++;
    my $room = $class->APP->node_by_id($id);
    push @open, { room_id => int($id), title => $room->title }
      if $room && $room->type->title eq 'room' && $room->admits($user);
  }
  return [ @open, { room_id => 0, title => 'outside' } ];
}

# A room's name and its topic, if it has one: { roomName, roomTopic }
sub name_and_topic
{
  my ($class, $room_id) = @_;

  my %about;
  if ($room_id == 0) {
    $about{roomName} = 'outside';
  } elsif (my $room = $class->DB->getNodeById($room_id)) {
    $about{roomName} = $room->{title};
  }

  my $topic = Everything::Settings->named('Room Topics')->{$room_id};
  $about{roomTopic} = $topic if defined $topic;

  return \%about;
}

# Give a room (0 is outside) a topic. Returns it as it'll be shown, or nothing if it can't be one.
sub set_topic
{
  my ($class, $room_id, $topic) = @_;
  $topic = Everything::Markup->clean($topic);
  return if $topic eq '' || $topic =~ /^No information/i;

  my $settings = $class->DB->getNode('Room Topics', 'setting');
  my $topics = Everything::Settings->of($settings);
  $topics->{$room_id} = $topic;
  Everything::Settings->save($settings, $topics);
  return $topic;
}

# The list of who's in which room (the room table) follows who has been on the site lately. Returns who
# came and went: [ { action => 'entrance' or 'departure', room, user } ]
sub refresh_members
{
  my ($class) = @_;
  my $DB = $class->DB;

  my %listed;
  my $csr = $DB->sqlSelectMany('room_id, member_user', 'room');
  while (my ($room_id, $user_id) = $csr->fetchrow_array) {
    $listed{$room_id}{$user_id} = 1;
  }
  $csr->finish;

  my @actions;
  my $threshold = $class->CONF->logged_in_threshold;
  $csr = $DB->sqlSelectMany('user_id', 'user', "lasttime > TIMESTAMPADD(SECOND, -$threshold, NOW())");
  while (my ($user_id) = $csr->fetchrow_array) {
    my $user = $class->APP->node_by_id($user_id) or next;
    next if delete $listed{$user->in_room}{$user_id};    # still there

    $user->list_in_room($user->in_room);
    push @actions, { action => 'entrance', room => $user->in_room, user => $user_id };
  }
  $csr->finish;

  # Whoever is left on the list has gone
  foreach my $room_id (keys %listed) {
    foreach my $user_id (keys %{ $listed{$room_id} }) {
      $DB->sqlDelete('room', "room_id=$room_id and member_user=$user_id");
      push @actions, { action => 'departure', room => $room_id, user => $user_id };
    }
  }
  return \@actions;
}

# Deletes the rooms nobody has used for a while, apart from the ones that always stay
sub delete_unused
{
  my ($class) = @_;
  my $DB = $class->DB;

  my %keep = map { $DB->getNode($_, 'room')->{node_id} => 1 } @{ $class->CONF->always_keep_rooms };
  my $csr = $DB->sqlSelectMany('roomdata_id', 'roomdata',
    'UNIX_TIMESTAMP(lastused_date) <= ' . (time() - $class->CONF->room_cleanup_threshold));

  my @deleted;
  while (my ($room_id) = $csr->fetchrow_array) {
    next if $keep{$room_id};
    my $room = $DB->getNodeById($room_id) or next;
    $DB->nukeNode($room, -1);    # by the system, not a person
    push @deleted, $room_id;
  }

  # Nobody stays in a room that no longer exists
  $class->move_everyone_outside(@deleted);
  return;
}

# For rooms that no longer exist. Only resets where people are: it doesn't put anyone on the list of who's
# here (most of them aren't). Returns how many people were moved.
sub move_everyone_outside
{
  my ($class, @room_ids) = @_;
  my $DB = $class->DB;

  @room_ids = grep { $_ > 0 } map { int($_ // 0) } @room_ids;
  return 0 unless @room_ids;

  my $in_list = join(',', @room_ids);
  my $user_ids = $DB->{dbh}->selectcol_arrayref("SELECT user_id FROM user WHERE in_room IN ($in_list)") || [];
  foreach my $user_id (@$user_ids) {
    my $user = $DB->getNodeById($user_id) or next;
    $user->{in_room} = 0;
    $DB->update_node_except_balances($user, -1);
  }
  $DB->sqlDelete('room', "room_id IN ($in_list)");

  return scalar(@$user_ids);
}

1;
