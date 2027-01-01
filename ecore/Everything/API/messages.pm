use Object::Pad;

class Everything::API::messages :isa(Everything::API);

use namespace::autoclean;
use JSON;
use Everything::Guard;
use Everything::Messages;
use Everything::Settings;

## no critic (ProhibitBuiltinHomonyms)

# The message forms stop at 512 characters; some add a line of their own to that
my $MAX_LENGTH = 1000;

sub routes
{
  return {
  'POST /:id/action/archive'       => 'archive',
  'POST /:id/action/delete'        => 'delete',
  'POST /:id/action/unarchive'     => 'unarchive',
  'POST /:id/action/delete_outbox' => 'delete_outbox',
  'POST /create'                   => 'create',
  'GET /count'                     => 'get_count',
  'GET /mailbox'                   => 'mailbox',
  'GET /'                          => 'get_all',
  'GET /:id'                       => 'get_single_message'
  }
}

sub get_all
{
  my ($self, $REQUEST) = @_;

  my $limit = $REQUEST->cgi->param("limit");
  $limit = defined($limit) ? int($limit) : undef;

  my $offset = $REQUEST->cgi->param("offset");
  $offset = defined($offset) ? int($offset) : undef;

  my $archive = $REQUEST->cgi->param("archive");
  $archive = defined($archive) ? int($archive) : 0;

  my $outbox = $REQUEST->cgi->param("outbox");
  $outbox = defined($outbox) ? int($outbox) : 0;

  my $for_user_id = $REQUEST->cgi->param("for_user");
  my $for_usergroup_id = $REQUEST->cgi->param("for_usergroup");
  my $from_user_id = $REQUEST->cgi->param("from_user");
  my $to_user_id = $REQUEST->cgi->param("to_user");

  # Determine which user's messages to fetch
  my $target_user = $REQUEST->user;

  # Allow viewing bot inboxes if user has permission
  if ($for_user_id && int($for_user_id) != $REQUEST->user->node_id) {
    my $can_access = $self->_can_access_bot_inbox($REQUEST, int($for_user_id));
    unless ($can_access) {
      $self->devLog("User cannot access bot inbox for user_id=$for_user_id");
      return [$self->HTTP_FORBIDDEN, { error => 'Cannot access this inbox' }];
    }
    $target_user = $self->APP->node_by_id(int($for_user_id));
    unless ($target_user) {
      return [$self->HTTP_BAD_REQUEST, { error => 'Invalid user' }];
    }
  }

  my $mail = Everything::Messages->new(user => $target_user);
  my @page = (limit => $limit, offset => $offset, archive => $archive, usergroup => $for_usergroup_id);
  if ($outbox) {
    # Sent tab. By default the author is the viewer, but when a bot
    # inbox is being viewed (for_user gated by the same bot-access
    # check above), surface the bot's outbox so editors get a complete
    # view of conversations the bot is part of. The Sent UI uses
    # `sendAsUser` to send-AS-the-bot already; this is its read-side
    # counterpart.
    # to_user / for_usergroup mirror the inbox-side from_user /
    # for_usergroup filters so the React side can use the same chip-row
    # state for both tabs.
    return [$self->HTTP_OK, $mail->sent(@page, to => $to_user_id)];
  } else {
    # Get received messages (inbox) with optional usergroup + sender filters
    return [$self->HTTP_OK, $mail->inbox(@page, from => $from_user_id)];
  }
}

# GET /api/messages/mailbox -- what the inbox and outbox pages open with: the first page of the viewer's
# own messages on the tab asked for (?outbox=1 for Sent), how many each tab has, and what they can
# filter by. A bot's inbox or one sender's messages come from get_all, which checks access itself.
my $PAGE_SIZE = 25;

sub mailbox
{
  my ($self, $REQUEST) = @_;
  my $mail = Everything::Messages->new(user => $REQUEST->user);
  my $sent   = $REQUEST->param('outbox') ? 1 : 0;

  return [$self->HTTP_OK, {
    success  => 1,
    messages => $sent ? $mail->sent(limit => $PAGE_SIZE) : $mail->inbox(limit => $PAGE_SIZE),
    inbox_count    => $mail->count('inbox'),
    archived_count => $mail->count('inbox', archive => 1),
    outbox_count   => $mail->count('outbox'),
    page_size      => $PAGE_SIZE,
    bots           => $self->_bot_inboxes($REQUEST),
    usergroups     => $self->_filter_usergroups($REQUEST),
  }];
}

# The bots whose inbox the viewer may open
sub _bot_inboxes
{
  my ($self, $REQUEST) = @_;
  my $DB = $self->DB;
  return [] unless $REQUEST->user->is_editor;

  my $setting = $DB->getNode('bot inboxes', 'setting') or return [];
  my $groups  = Everything::Settings->of($setting) || {};

  my @bots;
  foreach my $name (sort { lc($a) cmp lc($b) } keys %$groups)
  {
    my $bot = $DB->getNode($name, 'user') or next;
    next unless $self->_can_access_bot_inbox($REQUEST, $bot->{node_id});
    push @bots, { node_id => int($bot->{node_id}), title => $bot->{title}, requiredGroup => $groups->{$name} };
  }
  return \@bots;
}

# The usergroups worth filtering by: the ones the viewer has mail from, and the ones they're in now
sub _filter_usergroups
{
  my ($self, $REQUEST) = @_;

  my $user_id = $REQUEST->user->node_id;
  my $type_id = $self->DB->getType('usergroup')->{node_id};
  my $rows = $self->DB->{dbh}->selectall_arrayref(q{
    SELECT node.node_id, node.title FROM message JOIN node ON message.for_usergroup = node.node_id
      WHERE message.for_user = ? AND message.for_usergroup != 0 AND node.type_nodetype = ?
    UNION
    SELECT node.node_id, node.title FROM nodegroup JOIN node ON nodegroup.nodegroup_id = node.node_id
      WHERE nodegroup.node_id = ? AND node.type_nodetype = ?},
    {}, $user_id, $type_id, $user_id, $type_id);

  return [ map { +{ node_id => int($_->[0]), title => $_->[1] } } sort { lc($a->[1]) cmp lc($b->[1]) } @$rows ];
}

sub create
{
  my ($self, $REQUEST) = @_;

  my $data = $REQUEST->JSON_POSTDATA;

  # Messages keep the sender's line breaks (shown with white-space: pre-line, #4006); tidy
  # them so stray blank lines don't show: Windows line endings, trailing spaces on a line,
  # more than one blank line in a row, and blank space at either end.
  if (defined $data->{message} && !ref $data->{message})
  {
    my $message = $data->{message};
    $message =~ s/\r\n?/\n/g;
    $message =~ s/[ \t]+\n/\n/g;
    $message =~ s/\n{3,}/\n\n/g;
    $message =~ s/^\s+|\s+$//g;
    $data->{message} = $message;
  }

  return [$self->HTTP_OK, { success => 0, error => 'Write a message first.' }]
    unless defined $data->{message} && !ref $data->{message} && length $data->{message};
  return [$self->HTTP_OK, { success => 0, error => 'That message is too long.' }]
    if length $data->{message} > $MAX_LENGTH;

  # Who it's for: a node id (preferred), or a user or usergroup name. Underscores in a name
  # count as spaces, as in the chatterbox's /msg.
  my $deliver_to_node;
  if ($data->{for_id} && !ref $data->{for_id} && $data->{for_id} =~ /^\d+$/)
  {
    $deliver_to_node = $self->APP->node_by_id(int($data->{for_id}));
  }
  elsif (defined $data->{for} && !ref $data->{for} && $data->{for} =~ /\S/)
  {
    (my $name = $data->{for}) =~ s/^\s+|\s+$//g;
    (my $spaced = $name) =~ tr/_/ /;
    foreach my $try ($name, ($spaced ne $name ? $spaced : ()))
    {
      foreach my $type ('usergroup', 'user')
      {
        my $node = $self->DB->getNode($try, $type) or next;
        $deliver_to_node = $self->APP->node_by_id($node->{node_id});
        last;
      }
      last if $deliver_to_node;
    }
    return [$self->HTTP_OK, { success => 0, error => qq|There's no user or usergroup called "$name".| }]
      unless $deliver_to_node;
  }
  else
  {
    return [$self->HTTP_OK, { success => 0, error => 'Choose who to send the message to.' }];
  }

  unless ($deliver_to_node && $deliver_to_node->can("deliver_message"))
  {
    $self->devLog("Message recipient is not a user or usergroup");
    return [$self->HTTP_OK, { success => 0, error => 'Messages can only be sent to a user or usergroup.' }];
  }

  # Determine sender - allow sending as bot if permitted
  my $sender = $REQUEST->user;
  if ($data->{send_as} && int($data->{send_as}) != $REQUEST->user->node_id) {
    my $can_send_as = $self->_can_access_bot_inbox($REQUEST, int($data->{send_as}));
    if ($can_send_as) {
      $sender = $self->APP->node_by_id(int($data->{send_as}));
      $self->devLog("Sending message as bot: " . $sender->title);
    } else {
      $self->devLog("User not authorized to send as user_id=" . $data->{send_as});
      return [$self->HTTP_OK, { success => 0, error => 'Not authorized to send as this user' }];
    }
  }

  # user.deliver_message returns {successes => 1}, or {ignores => 1} when the recipient is
  # ignoring the sender. usergroup.deliver_message adds up its members' results; a sender
  # who isn't a member gets {errors => 1, errortext => [...]}.
  my $result = $deliver_to_node->deliver_message({"from" => $sender, "message" => $data->{message}});
  my $is_group = $deliver_to_node->type->title eq 'usergroup';

  unless ($result->{successes})
  {
    my $error = $result->{ignores} ? $deliver_to_node->title . ' is ignoring you'
      : $result->{errortext} ? join(' ', map { ref $_ ? @$_ : $_ } @{$result->{errortext}})
      : 'The message could not be delivered.';
    return [$self->HTTP_OK, { success => 0, error => $error, ($result->{ignores} ? (ignores => 1) : ()) }];
  }

  # Outbox entry for the sender, once per send: you said "message" to [recipient] (usergroup)
  my $recipient_label = '[' . $deliver_to_node->title . ']' . ($is_group ? ' (usergroup)' : '');
  $self->DB->sqlInsert("message_outbox", {
    "author_user" => $sender->node_id,
    "msgtext" => 'you said "' . $data->{message} . '" to ' . $recipient_label,
    "archive" => 0
  });

  return [$self->HTTP_OK, {
    success => 1,
    successes => $result->{successes},
    # Group members ignoring the sender; the message reached everyone else
    ignored_by => $result->{ignores} || 0,
    # The sender is a member of the group and gets their own copy: refresh their messages
    ($is_group ? (poll_messages => 1) : ()),
  }];
}

sub get_single_message
{
  my($self, $message) = @_;
  return $message;
}

sub archive
{
  my ($self, $message) = @_;
  return Everything::Messages->set_archived($message->{message_id}, 1);
}

sub unarchive
{
  my ($self, $message) = @_;
  return Everything::Messages->set_archived($message->{message_id}, 0);
}

sub delete
{
  my ($self, $message) = @_;
  return Everything::Messages->delete($message->{message_id});
}

sub get_count
{
  my ($self, $REQUEST) = @_;

  my $outbox = $REQUEST->cgi->param("outbox");
  $outbox = defined($outbox) ? int($outbox) : 0;

  my $archive = $REQUEST->cgi->param("archive");
  $archive = defined($archive) ? int($archive) : 0;

  my $for_user_id = $REQUEST->cgi->param("for_user");
  my $for_usergroup_id = $REQUEST->cgi->param("for_usergroup");
  my $from_user_id = $REQUEST->cgi->param("from_user");
  my $to_user_id = $REQUEST->cgi->param("to_user");

  # Determine which user's messages to count
  my $target_user = $REQUEST->user;

  if ($for_user_id && int($for_user_id) != $REQUEST->user->node_id) {
    my $can_access = $self->_can_access_bot_inbox($REQUEST, int($for_user_id));
    unless ($can_access) {
      return [$self->HTTP_FORBIDDEN, { error => 'Cannot access this inbox' }];
    }
    $target_user = $self->APP->node_by_id(int($for_user_id));
    unless ($target_user) {
      return [$self->HTTP_BAD_REQUEST, { error => 'Invalid user' }];
    }
  }

  # target_user already accounts for bot-inbox viewing (and auth checked
  # above), so this lets the count match whatever inbox/outbox the user
  # is viewing — including a bot's outbox when impersonating.
  my $box_type = $outbox ? 'outbox' : 'inbox';
  my $count = Everything::Messages->new(user => $target_user)
    ->count($box_type, archive => $archive, usergroup => $for_usergroup_id, from => $from_user_id, to => $to_user_id);

  return [$self->HTTP_OK, { count => $count, box => $box_type, archive => $archive }];
}

sub delete_outbox
{
  my ($self, $message_id) = @_;
  $self->DB->sqlDelete("message_outbox", "message_id=" . int($message_id));
  return { id => int($message_id) };
}

sub _outbox_operation_okay
{
  my ($orig, $self, $REQUEST, $id) = @_;

  if ($REQUEST->user->is_guest) {
    $self->devLog("Can't access outbox due to being Guest");
    return [$self->HTTP_FORBIDDEN];
  }

  # It's the user's own, or a bot's whose mailbox they may use (as for received messages)
  my $message = $self->DB->sqlSelectHashref("*", "message_outbox", "message_id=" . int($id));
  unless ($message && ($message->{author_user} == $REQUEST->user->node_id
    || $self->_can_access_bot_inbox($REQUEST, $message->{author_user}))) {
    $self->devLog("Can't access outbox message: not found or not owned by user");
    return [$self->HTTP_FORBIDDEN];
  }

  my $return = $self->$orig(int($id));
  if (UNIVERSAL::isa($return, "HASH")) {
    return [$self->HTTP_OK, $return];
  } else {
    return [$self->HTTP_OK, { id => $return }];
  }
}

sub _message_operation_okay
{
  my ($orig, $self, $REQUEST, $id) = @_;

  if($REQUEST->user->is_guest)
  {
    $self->devLog("Can't access path due to being Guest");
    return [$self->HTTP_FORBIDDEN];
  }

  my $message = Everything::Messages->find($id);
  unless($message)
  {
    $self->devLog("Can't access message due to it not being a valid message");
    return [$self->HTTP_FORBIDDEN];
  }

  # Allow access if:
  # 1. Message belongs to the logged-in user, OR
  # 2. User has permission to manage the bot inbox that owns this message
  my $can_access = ($message->{for_user}{node_id} // 0) == $REQUEST->user->node_id;

  # If not the user's own message, check if they can access the bot inbox
  unless ($can_access) {
    if ($message->{for_user} && $message->{for_user}->{node_id}) {
      $can_access = $self->_can_access_bot_inbox($REQUEST, $message->{for_user}->{node_id});
      if ($can_access) {
        $self->devLog("User has bot inbox access for message_id=$id, for_user=" . $message->{for_user}->{node_id});
      }
    }
  }

  if($can_access)
  {
    my $return = $self->$orig($message);
    if(UNIVERSAL::isa($return, "HASH"))
    {
      return [$self->HTTP_OK, $return];
    }else{
      return [$self->HTTP_OK, {"id" => $return}];
    }
  }else{
    return [$self->HTTP_FORBIDDEN];
  }
}

sub _can_access_bot_inbox
{
  my ($self, $REQUEST, $bot_user_id) = @_;

  # Must be at least an editor to access bot inboxes
  return 0 unless $REQUEST->user->is_editor;

  # Get bot inboxes configuration
  my $bot_setting = $self->DB->getNode('bot inboxes', 'setting');
  return 0 unless $bot_setting;

  my $bot_config = Everything::Settings->of($bot_setting);
  return 0 unless $bot_config;

  # Find the bot user
  my $bot_user = $self->DB->getNodeById($bot_user_id);
  return 0 unless $bot_user && $bot_user->{title};

  # Check if this is a configured bot
  my $required_group = $bot_config->{$bot_user->{title}};
  return 0 unless $required_group;

  # Admins can use every configured bot inbox
  return 1 if $REQUEST->user->is_admin;

  # Check if user is in the required group
  my $group_node = $self->DB->getNode($required_group, 'usergroup');
  return 0 unless $group_node;

  return $REQUEST->user->has_role($group_node);
}

guard NoGuest => qw(get_all create get_count mailbox);
guard \&_message_operation_okay => qw(archive unarchive delete get_single_message);
guard \&_outbox_operation_okay => qw(delete_outbox);

1;
