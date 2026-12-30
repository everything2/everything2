use Object::Pad;

class Everything::OtherUsers;

use Everything::Dates;
use Everything::Globals;

=head1 NAME

Everything::OtherUsers - who else is here, for the Other Users nodelet

=head1 SYNOPSIS

  my $data = Everything::OtherUsers->new(viewer => $user)->data;

=head1 DESCRIPTION

Who's in which room is the C<room> table, a row for each person (see C<refresh_members> in L<Everything::Node::room>).
What's shown of them depends on who is looking: a cloaked person, a borg or a new account only to those who may
know, and nobody the viewer ignores.

=cut

field $viewer :param;
field $settings = $viewer->VARS;

my $DAY = 24 * 60 * 60;

# With "show user actions" on, one in fifty is said to be doing something. No verb is one of the verbs.
my $ODDS  = 0.02;
my @VERBS = ('eating', 'watching', 'stalking', 'filing', 'noding', 'amazed by', 'tired of', 'crying for', 'thinking of',
  'fighting', 'bouncing towards', 'fleeing from', 'diving into', 'wishing for', 'skating towards', 'playing with',
  'upvoting', 'learning of', 'teaching', 'getting friendly with', 'frowned upon by', 'sleeping on', 'getting hungry for',
  'touching', 'beating up', 'spying on', 'rubbing', 'caressing', '');
my @NOUNS = ('a carrot', 'some money', 'EDB', 'nails', 'some feet', 'a balloon', 'wheels', 'soy', 'a monkey', 'a smurf',
  'an onion', 'smoke', 'the birds', 'you!', 'a flashlight', 'hash', 'your speaker', 'an idiot', 'an expert', 'an AI',
  'the human genome', 'upvotes', 'downvotes', 'their pants', 'smelly cheese', 'a pink elephant', 'teeth',
  'a hippopotamus', 'noders', 'a scarf', 'your ear', 'killer bees', 'an angst sandwich', 'Butterfinger McFlurry');

=head1 METHODS

=head2 data()

  {
    rooms                => [ { title, users => [ { userId, username, displayName, isCurrentUser, flags, action } ] } ],
    userCount            => how many there are altogether,
    currentRoomUserCount => and in the viewer's own room, which is the first of the rooms,
    currentRoom, currentRoomId,
    availableRooms       => [ { room_id, title } ], the ones they may enter,
    canCloak, isCloaked, canCreateRoom, createRoomSuspended,
    suspension           => { type => 'temporary', seconds_remaining } or { type => 'indefinite' } if they can't change rooms
  }

=cut

method data
{
  my $here = $viewer->in_room || 0;
  my (%in, $count);
  for my $person ($self->_people)
  {
    push @{$in{$person->{room_id}}}, $self->_shown($person);
    $count++;
  }

  my $room = $here ? $self->APP->node_by_id($here) : undef;
  return {
    userCount            => $count || 0,
    currentRoomUserCount => scalar @{$in{$here} || []},
    currentRoom          => $room ? $room->title : '',
    currentRoomId        => int $here,
    rooms                => [ map { { title => $self->_room_title($_), users => $in{$_} } } sort { $self->_own_first($a, $b) } keys %in ],
    availableRooms       => Everything::Node::room->open_to($viewer),
    canCloak             => $viewer->can_cloak,
    isCloaked            => $settings->{visible} ? 1 : 0,
    suspension           => $self->_kept_here,
    canCreateRoom        => $viewer->may_create_rooms,
    createRoomSuspended  => $viewer->is_suspended('room') ? 1 : 0,
  };
}

# The viewer's own room, then the rest, newest first
method _own_first
{
  my ($one, $other) = @_;
  my $here = $viewer->in_room || 0;
  return ($other == $here) <=> ($one == $here) || $other <=> $one;
}

method _room_title
{
  my ($id) = @_;
  return 'Outside' unless $id;
  my $room = $self->APP->node_by_id($id);
  return $room && $room->type->title eq 'room' ? $room->title : 'Unknown Room';
}

# Everybody the viewer gets to see, in order: by room, then whoever wrote last, then whoever has been here most days
method _people
{
  my $id = int $viewer->node_id;
  my %ignored = $viewer->is_admin ? ()
    : map { $_ => 1 } @{$self->DB->{dbh}->selectcol_arrayref("SELECT ignore_node FROM messageignore WHERE messageignore_id=$id")};

  my @people;
  my $csr = $self->DB->sqlSelectMany('member_user, room_id, visible, borgd', 'room', $viewer->infravision ? '1=1' : 'visible=0');
  while (my $row = $csr->fetchrow_hashref)
  {
    # A row for another room than the one they're in now is out of date
    next if $ignored{$row->{member_user}} || $row->{member_user} == $id && $row->{room_id} != ($viewer->in_room || 0);
    my $user = $self->APP->node_by_id($row->{member_user}) or next;

    my $latest = $user->VARS->{lastnoded} ? $self->APP->node_by_id($user->VARS->{lastnoded}) : undef;
    my $age    = time - Everything::Dates->epoch($user->createtime);
    my $wrote  = $latest && $latest->NODEDATA->{publishtime};
    push @people, {
      user    => $user,
      room_id => $row->{room_id},
      cloaked => $row->{visible},
      borged  => $row->{borgd},
      age     => $age,
      latest  => $latest,
      wrote   => $wrote && $age >= 30 * $DAY ? Everything::Dates->epoch($wrote) : 0,
      days    => $user->VARS->{votesrefreshed} || 0,
    };
  }
  $csr->finish;
  $self->DB->getCache->readNodeParams(map { $_->{user}->node_id } @people);

  @people = sort { $self->_own_first($a->{room_id}, $b->{room_id}) || $b->{wrote} <=> $a->{wrote} || $b->{days} <=> $a->{days} } @people;
  return @people;
}

method _shown
{
  my ($person) = @_;
  my $user = $person->{user};
  my $self_too = $user->node_id == $viewer->node_id ? 1 : 0;
  my $action = $settings->{showuseractions} ? $self->_action($person, $self_too) : undef;

  return {
    userId        => $user->node_id,
    username      => $user->title,
    displayName   => $user->costume || $user->title,
    isCurrentUser => $self_too,
    flags         => $self->_flags($person),
    $action ? (action => $action) : (),
  };
}

method _flags
{
  my ($person) = @_;
  my $user  = $person->{user};
  my $staff = $viewer->is_editor || $viewer->is_chanop;
  my $plain = $user->parameter('hide_chatterbox_staff_symbol');
  my $days  = int($person->{age} / $DAY);
  my $room  = $person->{room_id} && !$viewer->in_room ? $self->APP->node_by_id($person->{room_id}) : undef;

  return [
    $viewer->is_editor && $days <= 30 ? { type => 'newuser', days => $days, veryNew => $days <= 3 ? 1 : 0 } : (),
    $user->is_admin && !$plain ? { type => 'god' } : (),
    $user->in_group('Content Editors') && !$user->is_admin && !$plain ? { type => 'editor' } : (),
    $user->in_group('chanops') ? { type => 'chanop' } : (),
    $staff && $person->{borged} ? { type => 'borged' } : (),
    $person->{cloaked} ? { type => 'invisible' } : (),    # only listed for those who may know
    $room ? { type => 'room', roomId => $person->{room_id}, roomTitle => $room->title } : (),
  ];
}

# What they're up to, now and then: what they wrote in the last week, or something made up (never about the viewer)
method _action
{
  my ($person, $self_too) = @_;
  my $action;
  $action = { type => 'action', verb => $VERBS[rand @VERBS], noun => $NOUNS[rand @NOUNS] } if !$self_too && $ODDS > rand;

  my $latest = $person->{latest};
  if ($ODDS > rand && $latest && time - $person->{wrote} < 7 * $DAY && !$latest->NODEDATA->{notnew})
  {
    my $parent = $self->APP->node_by_id($latest->NODEDATA->{parent_e2node});
    $action = { type => 'recent', nodeId => $latest->node_id, nodeTitle => $latest->title, parentTitle => $parent ? $parent->title : '' };
  }
  return $action;
}

method _kept_here
{
  my $suspension = $viewer->is_suspended('changeroom') or return undef;    ## no critic (ProhibitExplicitReturnUndef)
  my $ends = $suspension->{ends} ? Everything::Dates->epoch($suspension->{ends}) : 0;
  return $ends ? { type => 'temporary', seconds_remaining => int($ends - time) } : { type => 'indefinite' };
}

1;
