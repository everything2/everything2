use Object::Pad;

class Everything::Chat;

use Everything::Dates;
use Everything::Globals;
use Everything::Messages;
use Everything::SecurityLog qw(:events);
use Everything::Settings;
use HTML::Entities ();

=head1 NAME

Everything::Chat - the chatterbox: what's said in a room, and the commands typed there

=head1 SYNOPSIS

  my $answer = Everything::Chat->new(user => $user)->run('/me waves');
  my $lines  = Everything::Chat->recent(room => 0, viewer => $user);

=head1 DESCRIPTION

C<run> takes whatever a member typed: something to say, or one of the commands below. It answers
C<{ success =E<gt> 1 }>, sometimes with C<warning>, C<info>, C<poll_messages> (they have a new private message)
or C<public_chatter_off>, or C<{ success =E<gt> 0, error =E<gt> 'why' }>.

A command is a method whose name starts with an underscore. It returns such an answer, or what C<say> returned:
when that's false, C<run> gives the member C<say>'s reason.

The other half is a room's messages, as class methods: C<recent>, C<clear> and C<archive_old>.

=cut

field $user :param;
field $vars :param(settings) //= $user->VARS;    # tests give their own
field $in_macro;
field $not_said;    # why the last say() didn't go up, in words for the member

# One /msg: how many names, and how long (as POST /api/messages/create has it)
my $MOST_NAMES = 20;
my $MOST_TEXT  = 1000;

my $SAID_AGAIN = q|You just said that, so it wasn't posted again.|;

#
# What somebody typed
#

method run
{
  my ($message) = @_;
  return unless defined $message && $user->node_id;

  $message =~ s/^\s+|\s+$//g;
  return unless $message ne '';

  # A borged or chat-suspended member can't post to the room, but private-message commands
  # still work, as they do from the compose box (#4834). A borg that has run out ends here
  # rather than at the next page load.
  $user->set_vars($vars) if $user->end_borg_if_over($vars);
  my $kept_out =
      $user->is_borged($vars) ? q|You are borged, so you can't chat until the countdown ends. You can still /msg.|
    : $user->is_suspended('chat') ? 'You are suspended from public chat. You can still /msg.'
    : undef;

  # Normalize command synonyms
  $message =~ s/^\/(small|aside|ooc|whispers?|monologue)\b/\/whisper/i;
  $message =~ s/^\/(aria|chant|song|rap|gregorianchant)\b/\/sing/i;
  $message =~ s/^\/(tomb|sepulchral|doom|reaper)\b/\/death/i;
  $message =~ s/^\/(conflagrate|immolate|singe|explode|limn)\b/\/fireball/i;
  $message =~ s/^\/my/\/me\'s/i;

  # /flip → /roll 1d2
  if ($message =~ /^\/(flip|coinflip)\s*$/i) {
    $message = "/rolls 1d2";
  }

  my $result;

  if ($message =~ /^\/(?:msg|tell)(\?)?\s+(.+)/is) {
    # /msg? and /tell? are online-only messages
    $result = $self->_msg(($1 // '') . $2);
  }
  elsif ($message =~ /^\/invite\s+(\S+)/i) {
    $result = $self->_invite($1);
  }
  elsif ($message =~ /^\/chatteroff/i) {
    $result = $self->_chatteroff;
  }
  elsif ($message =~ /^\/chatteron/i) {
    $result = $self->_chatteron;
  }
  elsif ($message =~ /^\/(unignore|ignore)\s+(.+)/i) {
    $result = $self->_ignore($1, $2);
  }
  elsif ($message =~ /^\/help\s*(.*)$/i) {
    $result = $self->_help($1);
  }
  elsif ($message =~ /^\/macro\s+(.+)$/i) {
    $result = $self->_macro($1);
  }
  elsif ($self->_looks_like_mistyped_msg($message)) {
    # A botched /msg ("/mgs bob ...", "msg bob ...") would post a private message to the
    # room. Hold it back, as the old chatterbox did, unless the member turned that off.
    return { success => 0, error => q|That looks like a mistyped /msg, so it wasn't posted. Use /msg <user> <text>.| };
  }
  elsif ($kept_out) {
    # Everything below posts to the room or acts on it
    return { success => 0, error => $kept_out };
  }
  elsif ($message =~ /^\/me\s+(.+)/i || $message =~ /^\/me\'s\s+(.+)/i) {
    # As typed: the chatterbox formats it
    $result = $self->say($message);
  }
  elsif ($message =~ /^\/rolls?\s+(.*)$/i) {
    $result = $self->_roll($1);
  }
  elsif ($message =~ /^\/fireball\s+(.+)/i) {
    $result = $self->_fireball($1);
  }
  elsif ($message =~ /^\/sanctify\s+(.+)/i) {
    $result = $self->_sanctify($1);
  }
  elsif ($message =~ /^\/borg\s+(\S+)(?:\s+(.+?)$)?/i) {
    $result = $self->_borg($1, $2);
  }
  elsif ($message =~ /^\/fakeborg\s+(.+)/i) {
    $result = $self->_fakeborg($1);
  }
  elsif ($message =~ /^\/drag\s+(\S+)/i) {
    $result = $self->_drag($1);
  }
  elsif ($message =~ /^\/topic\s+(.+)$/i) {
    $result = $self->_topic($1);
  }
  elsif ($message =~ /^\/sayas\s+(\S+)\s+(.+)$/si) {
    $result = $self->_sayas($1, $2);
  }
  elsif ($message =~ /^\/(whisper|sing|death|sings|me\'s)\s+/i) {
    # The chatterbox gives these their own look
    $result = $self->say($message);
  }
  elsif ($message =~ /^\//) {
    # One of the easter eggs, or nothing we know
    $result = $self->_egg($message);
  }
  else {
    $result = $self->say($message);
  }

  return $result if ref($result) eq 'HASH' && exists $result->{success};

  return { success => 1 } if $result;
  return { success => 0, error => $not_said // 'Message not posted' };
}

# Say $message in the room they're in. True if it went up: it doesn't if they've turned public chatter off, may
# not chat, or said the same thing in the last eight minutes.
method say
{
  my ($message) = @_;
  undef $not_said;
  return unless defined $message && $user->node_id;
  if ($vars->{publicchatteroff}) {
    $not_said = q|Public chatter is off, so your message wasn't posted. Type /chatteron to turn it back on.|;
    return;
  }

  $message = substr($message, 0, 512);

  my ($last) = $self->DB->sqlSelect('trim(msgtext)', 'message',
    'for_user=0 and tstamp >= date_sub(now(), interval 480 second) and author_user=' . int($user->node_id),
    'order by message_id desc limit 1');
  my $trimmed = $message;
  $trimmed =~ s/^\s+//;
  $trimmed =~ s/\s+$//;
  if (($last // '') eq $trimmed) {
    $not_said = $SAID_AGAIN;
    return;
  }

  return if $user->is_suspended('chat');
  return if defined($vars->{infected}) && $vars->{infected} == 1;

  $self->_post($user, $message);
  return 1;
}

# $message in this member's room, from $author
method _post
{
  my ($author, $message) = @_;
  return $self->DB->sqlInsert('message', {
    msgtext     => $message,
    author_user => $author->node_id,
    for_user    => 0,
    room        => $user->in_room,
  });
}

# What the borg tells somebody privately
method _borg_tells
{
  my ($to, $message) = @_;
  return $self->DB->sqlInsert('message', {
    msgtext     => $message,
    author_user => $self->_borg_itself->node_id,
    for_user    => $to->node_id,
  });
}

method _borg_itself { return $self->APP->node_by_name('EDB', 'user') }

# The member a command names, where an underscore can stand for a space
method _member
{
  my ($name) = @_;
  my $member = $self->APP->node_by_name($name, 'user');
  return $member if $member;
  $name =~ s/_/ /g;
  return $self->APP->node_by_name($name, 'user');
}

# How to use the commands that need something after them
my %USAGE = (
  msg      => '/msg <user> <text>',
  invite   => '/invite <user>',
  ignore   => '/ignore <user>',
  unignore => '/unignore <user>',
  macro    => '/macro <name>',
  roll     => '/roll 3d6 (or 3d6+1, or 4d6keep3)',
  fireball => '/fireball <user>',
  sanctify => '/sanctify <user>',
  borg     => '/borg <user>',
  fakeborg => '/fakeborg <name>',
  drag     => '/drag <user>',
  topic    => '/topic <text>',
  sayas    => '/sayas <user> <text>',
);
$USAGE{tell}  = $USAGE{msg};
$USAGE{rolls} = $USAGE{roll};

method _usage
{
  my ($usage) = @_;
  return { success => 0, error => "Nothing was posted. Usage: $usage" };
}

#
# Commands anybody can use, wherever they're allowed to chat
#

# /msg user text, /msg {user1 user2} text. A ? after the command or the names means only if they're here now.
method _msg
{
  my ($rest) = @_;

  my $is_ono = 0;
  my @recipients;
  my $message_text;

  if ($rest =~ /^\?\s*(.+)$/) {
    $is_ono = 1;
    $rest = $1;
  }

  if (my ($names, $said) = $rest =~ /^\{(.+?)\}\??\s+(.+)$/s) {
    @recipients = split(/\s+/, $names);
    $message_text = $said;
    $is_ono = 1 if $rest =~ /\}\?/;
  }
  elsif ($rest =~ /^(\S+)\??\s+(.+)$/s) {
    @recipients = ($1);
    $message_text = $2;
    $is_ono = 1 if $1 =~ /\?$/;
    $recipients[0] =~ s/\?$//;
  }
  else {
    return $self->_usage($USAGE{msg});
  }

  return $self->_usage($USAGE{msg}) unless $message_text =~ /\S/;
  return { success => 0, error => "Nothing was sent. /msg goes to $MOST_NAMES people at most, and a usergroup counts as one." } if @recipients > $MOST_NAMES;
  return { success => 0, error => "Nothing was sent. A message can have $MOST_TEXT characters." } if length $message_text > $MOST_TEXT;

  my $result = $user->send_message(\@recipients, $message_text, online_only => $is_ono);
  my @errors = @{ $result->{errors} || [] };
  # To a usergroup they're in, it comes to them too, so the page looks for it
  my $sent = $result->{sent_to} && @{ $result->{sent_to} } ? 1 : 0;

  if (@errors) {
    return { success => 0, error => join(', ', @errors) } unless $sent;

    # It went to some: others are blocking the sender, or a name was mistyped
    my @not_found = grep { /not found/ } @errors;
    my $blocked_count = @errors - @not_found;
    my $warning = 'Message sent, but ' . join('; ',
      ($blocked_count == 1 ? '1 user is blocking you' : $blocked_count ? "$blocked_count users are blocking you" : ()),
      map { lcfirst } @not_found);
    return { success => 1, warning => $warning, poll_messages => 1 };
  }

  return $result->{success} ? { success => 1, poll_messages => $sent } : { success => 0, error => 'Message not sent' };
}

# /invite user: a private message asking them to this room
method _invite
{
  my ($name) = @_;
  my $message = 'come join me outside';
  if ($user->in_room) {
    my $room = $self->DB->getNodeById($user->in_room);
    $message = 'come join me in [' . ($room ? $room->{title} : 'my room') . ']';
  }
  return $user->send_message($name, $message);
}

# The chatterbox switches to its "chatter off" notice, and back, without a reload
method _chatteroff
{
  $vars->{publicchatteroff} = 1;
  $user->set_vars($vars);
  return { success => 1, public_chatter_off => 1 };
}

method _chatteron
{
  delete $vars->{publicchatteroff};
  $user->set_vars($vars);
  return { success => 1, public_chatter_off => 0 };
}

# /ignore user, /unignore user
method _ignore
{
  my ($which, $name) = @_;

  $name =~ s/^\s+|\s+$//g;
  return { success => 0, error => "Usage: /$which <user>" } unless length $name;

  my $member = $self->_member($name);
  return { success => 0, error => "User '$name' not found" } unless $member;

  my $ignore = lc($which) eq 'unignore' ? 0 : 1;
  $user->set_message_ignore($member->node_id, $ignore);
  return { success => 1, message => ($ignore ? 'Now' : 'No longer') . ' ignoring ' . $member->title . '.' };
}

# /help topic: Virgil sends what the 'help topics' setting has on it
method _help
{
  my ($topic) = @_;

  my $settings = $self->DB->getNode('help topics', 'setting');
  my $topics = $settings ? Everything::Settings->of($settings) : undef;
  return { success => 0, error => 'Help system unavailable' } unless $topics;

  $topic =~ s/^\s+|\s+$//g;
  $topic =~ s/\s+/_/g;
  $topic = lc($topic) || 'help';

  my $text = $topics->{$topic};
  return { success => 0, error => "Unknown help topic: $topic. Try /help for a list of topics." } unless $text;

  # Another name for a topic
  my ($other) = $text =~ /^\/help\s+(.+)$/i;
  return $self->_help($other) if $other;

  my $virgil = $self->APP->node_by_name('Virgil', 'user');
  return { success => 0, error => 'Help system unavailable (Virgil not found)' } unless $virgil;

  # They're stored with entities (&lt; and so on), and shown as text
  my $result = $virgil->send_message($user, HTML::Entities::decode_entities($text));
  return { success => 0, error => "Could not send help message: $result->{error}" } unless $result->{success};
  return { success => 1, poll_messages => 1 };
}

#
# Commands that say something in the room
#

# /roll 3d6+1
method _roll
{
  my ($dice) = @_;
  my $result = $self->_roll_dice($dice);
  my $posted = $self->say($result->{message} || '/rolls poorly, format: 3d6[+1]');
  return $posted if $posted || ($not_said // '') ne $SAID_AGAIN;
  return { success => 0, error => q|That came up the same as last time, so it wasn't posted again.| };
}

# { success, message } for dice notation: XdY[+/-Z][keepN], such as 3d6, 2d20+5, 4d6keep3, 1d100-10
method _roll_dice
{
  my ($dice) = @_;
  return { success => 0, error => 'No dice roll specified' } unless defined $dice && length $dice;

  $dice =~ s/\s//g;
  return { success => 0, error => 'Invalid format', message => '/rolls poorly, format: 3d6&#91;+1&#93;' }
    unless $dice =~ m/((\d+)d(-?\d+)(([\+-])(\d+))?(keep(\d+))?)/i;

  my ($notation, $count, $sides, $sign, $modifier, $kept) = ($1, int($2), int($3), $5, $6, int($8 || 0));

  return { success => 0, error => 'Too many dice', message => '/rolls too many dice and makes a mess.' } if $count > 1000;
  return { success => 0, error => 'Negative dice sides', message => '/rolls anti-dice, keep them away from the normal dice please.' }
    if $sides < 0;

  $kept = $count if $kept <= 0 || $kept > $count;

  my @rolled;
  my $total = 0;
  if ($sides > 0) {
    # Highest first, for keepN
    @rolled = reverse sort { $a <=> $b } map { int(rand($sides)) + 1 } 1 .. $count;
    $total += $_ foreach @rolled[0 .. $kept - 1];
  }
  $total += $sign eq '+' ? $modifier : -$modifier if defined $sign && defined $modifier;

  return { success => 1, roll_notation => $notation, total => $total, dice => \@rolled, message => "/rolls $notation &rarr; $total" };
}

# /fireball user: costs an egg, and gives them 5 GP and a point of sanctity
method _fireball
{
  my ($name) = @_;

  # Level 15 (admins skip the level, not the egg)
  my $level = 15;
  return { success => 0, error => "You must be level $level or higher to use /fireball" }
    unless $user->level >= $level || $user->is_admin;

  my $member = $self->_member($name);
  $name =~ s/_/ /g;
  return { success => 0, error => "User '$name' not found" } unless $member && !$member->is_guest;
  return { success => 0, error => 'You cannot fireball yourself' } if $member->node_id == $user->node_id;

  # No egg: the fireball fizzles, in public
  return $self->say("/me's fireball fizzles.") unless $vars->{easter_eggs} && $vars->{easter_eggs} > 0;

  # Post first and spend the egg only if it went up, as the other egg commands do
  my @verbs = qw(fireball conflagrate immolate singe explode limn);
  my $verb = $verbs[ int(rand(10)) ] // 'fireball';
  my $posted = $self->say("/$verb " . $member->title);
  return $posted unless $posted;
  $self->_spend_egg;

  $member->add_sanctity(1);
  $member->add_gp(5);

  my $from = $self->APP->node_by_name('fireball', 'user') || $self->APP->node_by_name('Cool Man Eddie', 'user');
  $from->send_message($member,
    'WHOOSH! You feel yourself engulfed in flames! It burns! It burns! Or does it? After a moment, '
    . 'you feel a pleasant sensation. Like a warm embrace. And you realize that this is not fire '
    . 'after all, but [5 GP|love]. The kind of love that could only have come from user [' . $user->title . '].')
    if $from;

  return { success => 1 };
}

method _spend_egg
{
  $vars->{easter_eggs}--;
  $user->set_vars($vars);
  return;
}

# /sanctify user: 10 GP of theirs, as on the Sanctify page
method _sanctify
{
  my ($name) = @_;

  my $member = $self->_member($name);
  $name =~ s/_/ /g;
  return { success => 0, error => "User '$name' not found" } unless $member;

  my $result = $user->sanctify($member, in_catbox => 1);
  return $result unless $result->{success};

  # The GP has moved, so it worked even if the room declines the post (a repeat, chatter off)
  $self->say('/sanctify ' . $member->title);
  return { success => 1 };
}

# A "/word" that may be one of the easter eggs in the 'egg commands' setting. The action's text there has a ~ where
# the member's name goes, or it goes at the end. It's said as a /me.
method _egg
{
  my ($message) = @_;

  my $eggs = Everything::Settings->named('egg commands');

  my ($word, $name) = $message =~ /^\/(\S+)(?:\s+(.+?))?\s*$/ or return $self->_unknown($message);

  # A plural will do
  my $action = $eggs->{$word} || $eggs->{ substr($word, 0, -1) };
  return $self->_unknown($message) unless $action;

  # An egg needs somebody to throw it at
  return $vars->{noTypoCheck} ? $self->say($message) : $self->_usage("/$word <user>") unless defined $name;

  # From here it is a known egg, so say why it can't be thrown (#4058)
  return { success => 0, error => "You're out of easter eggs. Visit the Gift Shop for more." }
    unless $vars->{easter_eggs} && $vars->{easter_eggs} > 0;

  my $member = $self->APP->node_by_name($name, 'user');
  if (!$member) {
    $member = $self->_member($name) or return { success => 0, error => qq|User "$name" not found.| };
    $name =~ tr/_/ /;
  }
  return { success => 0, error => "You can't use an easter egg on yourself." } if $member->node_id == $user->node_id;

  $action = $action =~ /~/ ? $action =~ s/~/$name/gr : "$action $name";

  # The egg is spent only when the action actually reaches the room
  my $posted = $self->say("/me $action");
  return $posted unless $posted;
  $self->_spend_egg;
  $member->add_gp(3);
  return $posted;
}

# Command words the chatterbox shows in the room as typed: with no text after them they still post
my %ROOM_COMMAND_WORDS = map { $_ => 1 } qw(small aside whisper whispers death monologue sing sings me me's);

# A "/word" that isn't a command, or is one with nothing after it. Neither reaches the room; members who set
# noTypoCheck get it posted as typed.
method _unknown
{
  my ($message) = @_;
  my ($word) = $message =~ m{^/(\S*)};
  $word //= '';
  return $self->say($message) if $vars->{noTypoCheck} || $ROOM_COMMAND_WORDS{lc $word};

  my $command = lc($word) =~ s/\?$//r;
  return $self->_usage($USAGE{$command}) if $USAGE{$command};
  return { success => 0, error => qq|"/$word" isn't a chat command, so nothing was posted. Type /help for the list.| };
}

# Does this look like a botched /msg ("/mgs bob hi", "msg bob hi", "/smg bob hi")? An optional leading symbol, then
# a three-letter word that is one slip from "msg", then more text. Off when the member set noTypoCheck.
method _looks_like_mistyped_msg
{
  my ($message) = @_;
  return 0 if $vars->{noTypoCheck};
  return $message =~ /^[^\w\s]?(?:[a-z]sg|ms[a-z]|smg|mgs)\??\s+\S/i ? 1 : 0;
}

#
# Staff commands
#

# Why they can't use a chanop's command, if they can't
method _not_chanop
{
  my ($command) = @_;
  return if $user->has_role('chanop');
  return { success => 0, error => "You must be a chanop or administrator to use /$command" };
}

# /borg user [reason]: they can't chat for a while, longer each time. Nothing is said in the room (off since 2008,
# #4949): only the two of them are told.
method _borg
{
  my ($name, $reason) = @_;
  if (my $refused = $self->_not_chanop('borg')) { return $refused }

  my $member = $self->_member($name);
  if (!$member) {
    $name =~ s/_/ /g;
    $self->_borg_tells($user, "Can't borg 'em, $name doesn't exist on this system!");
    return { success => 0, error => "User '$name' not found" };
  }

  my $why = $reason ? ": $reason" : '';
  $self->_borg_tells($member, '[' . $user->title . "] instructed me to eat you$why");
  $self->_borg_tells($user, 'you instructed me to eat [' . $member->title . '] (' . $member->node_id . ")$why");
  $member->borg;
  return 1;
}

# /fakeborg name: the borg says it ate somebody, who doesn't have to exist
method _fakeborg
{
  my ($name) = @_;
  if (my $refused = $self->_not_chanop('fakeborg')) { return $refused }

  $name =~ s/^\s+|\s+$//g;
  return { success => 0, error => 'Usage: /fakeborg <name>' } unless length $name;

  my @bursts = (
    '*BURP*', 'Mmmm...', "[$name] is good food!", "[$name] was tasty!",
    "keep 'em coming!", "[$name] yummy! More!", '[EDB] needed that!',
    '*GULP*', 'moist noder flesh', '*B R A P *'
  );
  $self->_post($self->_borg_itself, "/me has swallowed [$name]. " . $bursts[int(rand(@bursts))]);
  return 1;
}

# /drag user: into this room, and they can't leave for five minutes
method _drag
{
  my ($name) = @_;
  if (my $refused = $self->_not_chanop('drag')) { return $refused }

  my $member = $self->_member($name);
  if (!$member) {
    $self->_borg_tells($user, "Could not find user to drag: '$name'");
    return { success => 0, error => "User '$name' not found" };
  }

  my $room_id = $user->in_room || 0;
  my $where = 'outside';
  if ($room_id) {
    my $room = $self->DB->getNodeById($room_id);
    $where = $room ? "into $room->{title}" : 'into the room';
  }

  $member->change_room($room_id, 'force');
  $member->suspend('changeroom', $user->node_id, 60 * 5);
  $self->_borg_tells($member, "You have been dragged $where for five minutes");
  return 1;
}

# /topic text: this room's topic. Everybody else buys a token in the gift shop to change it outside.
method _topic
{
  my ($topic) = @_;
  if (my $refused = $self->_not_chanop('topic')) { return $refused }

  $topic =~ s/^\s+|\s+$//g;
  return { success => 0, error => 'Usage: /topic <text>' } unless length $topic;

  my $room_id = $user->in_room || 0;
  $topic = Everything::Node::room->set_topic($room_id, $topic);
  return { success => 0, error => 'Invalid topic.' } unless defined $topic;

  my $room = $room_id ? $self->DB->getNodeById($room_id) : undef;
  my $name = !$room_id ? 'outside' : $room ? $room->{title} : "missing room ($room_id)";
  Everything::SecurityLog->record(SECLOG_GIFTSHOP_TOPIC, $user, '[' . $user->title . "[user]] changed $name topic to '$topic'");
  return { success => 1, message => 'Topic set.' };
}

# /sayas name text, for admins only: speak as one of the site's own accounts
my %PERSONAS = (
  webster  => 'Webster 1913', edb    => 'EDB',     klaproth => 'Klaproth',
  eddie    => 'Cool Man Eddie', bear  => 'Giant Teddy Bear',
  virgil   => 'Virgil', guest => 'Guest User', gu => 'Guest User',
);

method _sayas
{
  my ($name, $text) = @_;
  return { success => 0, error => 'You must be an administrator to use /sayas' } unless $user->is_admin;

  my $title = $PERSONAS{ lc $name };
  return { success => 0, error => 'To sayas, give a user: EDB, eddie, virgil, Bear, Klaproth, Webster, or guest' } unless $title;
  my $persona = $self->APP->node_by_name($title, 'user');
  return { success => 0, error => "Persona '$title' not found" } unless $persona;

  $self->_post($persona, $text);
  return 1;
}

# /macro name [parameters], for editors: runs the lines they wrote in Admin Settings
method _macro
{
  my ($args) = @_;
  return { success => 0, error => "Sorry, you aren't allowed to use macros yet." } unless $user->is_editor;
  return { success => 0, error => "A macro can't run a macro." } if $in_macro;

  my ($name, $params) = $args =~ /^(\S+)\s*(.*)?$/;
  return { success => 0, error => 'Invalid macro syntax. Use: /macro name [params]' } unless $name;
  return { success => 0, error => qq|"$name" isn't a valid macro name| } unless $name =~ /^[A-Za-z0-9_\-]+$/;

  my $text = $vars->{"chatmacro_$name"};
  return { success => 0, error => qq|"$name" doesn't exist. Define Macros in Admin Settings.| } unless $text;

  # $0 is their own name, $1 and on are the parameters
  my @args = ($user->title =~ s/ /_/gr, $params ? split(/\s+/, $params) : ());
  my $sent = 0;
  my @errors;

  foreach my $line (split /\n/, $text) {
    # Only /say does anything; blank lines and # comments are fine
    next if $line =~ /^\s*#/;
    next unless $line =~ /^\s*\/say\s+(.+)$/i;
    my $message = $self->_fill_in($1, @args) or next;

    $in_macro = 1;
    my $result = $self->run($message);
    $in_macro = 0;
    next unless ref($result) eq 'HASH';
    if ($result->{success}) { $sent++ }
    elsif ($result->{error}) { push @errors, $result->{error} }
  }

  return { success => 1, info => "Macro '$name' executed ($sent message(s) sent)" } if $sent;
  return { success => 0, error => "Macro '$name' failed: " . join('; ', @errors) } if @errors;
  return { success => 0, error => "Macro '$name' produced no output" };
}

# A macro's line with its variables filled in: $N is a parameter, $N+ that one and all after it, $* all of them.
# Curly braces become square brackets, so that a link can be written in a macro.
method _fill_in
{
  my ($line, @args) = @_;
  my @words;
  foreach my $word (split /\s+/, $line) {
    if ($word =~ /^\$(\d+)\+$/) { push @words, @args[$1 .. $#args] if $1 <= $#args }
    elsif ($word =~ /^\$(\d+)$/) { push @words, $args[$1] if defined $args[$1] }
    elsif ($word =~ /^\$\*$/) { push @words, @args[1 .. $#args] if @args > 1 }
    else { push @words, $word =~ tr/{}/[]/r }
  }
  return join ' ', @words;
}

#
# A room's messages
#

# The latest things said in a room, newest first, as the chatterbox shows them. Takes room (0, outside, unless
# told), limit (30, and at most 100), offset, since (a UTC time; the last few minutes unless told) and viewer, whose
# ignored members are left out.
sub recent
{
  my ($class, %want) = @_;

  my $limit = int($want{limit} || 30);
  $limit = 30 if $limit < 1;
  $limit = 100 if $limit > 100;
  my $offset = int($want{offset} || 0);
  $offset = 0 if $offset < 0;

  # Only a time ("2025-11-24T12:00:00Z" or "2025-11-24 12:00:00") counts as one
  my $since = $want{since};
  my $after;
  if (defined $since && $since =~ /^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2}(?:\.\d+)?)Z?$/) {
    $after = "'$1 $2'";
  } else {
    $after = 'DATE_SUB(NOW(), INTERVAL ' . int($class->CONF->chatter_time_window_minutes) . ' MINUTE)';
  }

  # By message_id too: tstamp is in whole seconds, so on its own it leaves messages sent in the same second in no
  # particular order, and a page could repeat or skip one (#4554)
  my $rows = $class->DB->{dbh}->selectall_arrayref('SELECT * FROM message WHERE for_user=0 AND room=' . int($want{room} || 0)
    . " AND tstamp > $after ORDER BY tstamp DESC, message_id DESC LIMIT $limit OFFSET $offset", { Slice => {} }) || [];

  my %ignored;
  if (my $viewer = $want{viewer}) {
    %ignored = map { $_ => 1 } @{ $class->DB->{dbh}->selectcol_arrayref(
      'SELECT ignore_node FROM messageignore WHERE messageignore_id=' . int($viewer->node_id)) || [] };
  }

  # During Halloween, a sender in costume is shown by their costume (still linking to them)
  my $halloween = Everything::Dates->is_halloween;
  my (@messages, %costume);
  foreach my $row (@$rows)
  {
    next if $ignored{$row->{author_user}};
    my $message = Everything::Messages->json($row);
    if ($halloween) {
      my $author_id = int($row->{author_user} || 0);
      if (!defined $costume{$author_id}) {
        my $author = $class->APP->node_by_id($author_id);
        $costume{$author_id} = $author ? $author->costume : '';
      }
      $message->{author_user}{costume} = $costume{$author_id} if length $costume{$author_id};
    }
    push @messages, $message;
  }
  return \@messages;
}

# Delete what's been said in the room $user is in, for chanops, or in every one ($scope 'all'), for admins.
# Returns { success => 1, deleted, scope } or { success => 0, forbidden => 1, error }.
sub clear
{
  my ($class, $by, $scope) = @_;
  my $DB = $class->DB;

  if (($scope // '') eq 'all') {
    return { success => 0, forbidden => 1, error => 'Administrator access required' } unless $by->is_admin;
    my $deleted = $DB->sqlDelete('message', 'for_user=0');
    Everything::SecurityLog->record(SECLOG_CATBOX_FLUSH, $by, 'All public chat flushed.');
    return { success => 1, deleted => int($deleted), scope => 'all' };
  }

  return { success => 0, forbidden => 1, error => 'Chanop access required' } unless $by->is_chanop;
  my $room_id = int($by->in_room);
  my $room = $room_id ? $DB->getNodeById($room_id) : undef;
  my $where = $room ? "room '$room->{title}'" : $room_id ? "expired room (#$room_id)" : 'outside';
  my $deleted = $DB->sqlDelete('message', "for_user=0 AND room=$room_id");
  Everything::SecurityLog->record(SECLOG_CATBOX_FLUSH, $by, "Chat $where flushed.");
  return { success => 1, deleted => int($deleted), scope => 'room', room => $room_id };
}

# Move what was said more than a few minutes ago to the archive (cron). Returns how many messages.
sub archive_old
{
  my ($class) = @_;
  my $old = 'TIMESTAMPADD(SECOND, -' . int($class->CONF->chatterbox_cleanup_threshold) . ', NOW()) > tstamp AND for_user=0';

  $class->DB->{dbh}->do("INSERT INTO publicmessages (message_id, msgtext, tstamp, author_user)
    SELECT message_id, msgtext, tstamp, author_user FROM message WHERE $old ORDER BY tstamp ASC
    ON DUPLICATE KEY UPDATE publicmessages.tstamp = message.tstamp");
  return int($class->DB->sqlDelete('message', $old) || 0);
}

1;
