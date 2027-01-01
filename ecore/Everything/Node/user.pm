use Object::Pad;

class Everything::Node::user :isa(Everything::Node::document) :does(Everything::Node::helper::setting);

use Everything::Achievements;
use Everything::Markup;
use Everything::Password ();
use Everything::Random ();
use Everything::ClientAddress;
use Everything::Dates;
use Everything::Mail;
use Everything::SecurityLog qw(:events);
use Everything::Settings;
use Carp ();
use Digest::MD5;
use Digest::SHA ();
use Encode ();
use JSON ();
use Scalar::Util qw(blessed);

# Once they're asked for
field $writeup_count;
field $memberships;

## no critic (ProhibitBuiltinHomonyms)

sub json_display
{
  my ($self, $viewer) = @_;

  my $values = $self->SUPER::json_display($viewer);

  # User image
  if ($self->NODEDATA->{imgsrc}) {
    $values->{imgsrc} = $self->NODEDATA->{imgsrc};
  }

  # Bio (doctext from document table)
  $values->{doctext} = $self->NODEDATA->{doctext} || '';

  # Account lock status, for the staff who are shown it (editors and chanops, like the other
  # staff-only profile fields)
  if ($self->NODEDATA->{acctlock} && blessed($viewer) && $viewer->can("is_chanop") && ($viewer->is_editor || $viewer->is_chanop)) {
    my $locker = $self->APP->node_by_id($self->NODEDATA->{acctlock});
    $values->{acctlock} = $locker ? $locker->json_reference : { node_id => $self->NODEDATA->{acctlock} };
  }

  my $bookmarks = $self->bookmarks($viewer);
  if(scalar @$bookmarks)
  {
    $values->{bookmarks} = $bookmarks;
  }

  if(my $t = $self->lasttime)
  {
    $values->{lasttime} = Everything::Dates->iso($t) if $self->shows_lasttime_to($viewer);
  }

  # `numcools` was dropped from this list (#3957) — it duplicated the
  # descriptively-named `cools_spent` field set below. The `numcools`
  # *method* is still used internally to compute `cools_spent`; we just
  # don't ship the same value under two keys in the user JSON anymore.
  foreach my $num("experience","GP","numwriteups","is_online","level")
  {
    my $val = $self->$num;
    # Ensure numeric - some values like level may be non-numeric in edge cases
    $values->{$num} = (defined $val && $val =~ /^-?\d+$/) ? int($val) : 0;
  }

  foreach my $text("mission","motto","employment","specialties","leveltitle")
  {
    my $t = $self->$text;
    if($t)
    {
      $values->{$text} = $t;
    }
  }

  if(my $fwd = $self->message_forward_to)
  {
    $values->{message_forward_to} = $fwd->json_reference;
  }

  # User settings that affect display
  my $settings = $self->VARS || {};
  $values->{hidelastseen}  = $settings->{hidelastseen} ? 1 : 0;
  $values->{hidelastnoded} = $settings->{hidelastnoded} ? 1 : 0;
  $values->{hidemsgme}     = $settings->{hidemsgme} ? 1 : 0;

  # Last noded writeup - use database query for accuracy (not cached VARS)
  unless ($settings->{hidelastnoded}) {
    # Build exclusion clause for maintenance nodes
    my $maint_nodes = $self->maintenance_writeups;
    my $maint_str = '';
    if ($maint_nodes && @$maint_nodes) {
      $maint_str = ' AND node_id NOT IN (' . join(', ', @$maint_nodes) . ')';
    }

    # Query for most recent published writeup
    my $lastnoded_id = $self->DB->sqlSelect(
      'node_id',
      'node JOIN writeup ON node_id=writeup_id',
      'author_user=' . $self->node_id . $maint_str,
      'ORDER BY publishtime DESC LIMIT 1'
    );

    if ($lastnoded_id) {
      my $lastnoded = $self->APP->node_by_id($lastnoded_id);
      if ($lastnoded) {
        my $parent = $self->APP->node_by_id($lastnoded->NODEDATA->{parent_e2node});
        $values->{lastnoded} = {
          writeup => $lastnoded->json_reference,
          e2node  => $parent ? $parent->json_reference : undef
        };
      }
    }
  }

  # Usergroup memberships, as this viewer may see them
  my @groups;
  foreach my $group (@{$self->usergroups_visible_to($viewer)}) {
    push @groups, $group->json_reference;
  }
  $values->{groups} = \@groups if @groups;

  # Categories maintained, unless this member hides them from this viewer
  my @categories;
  foreach my $cat (@{$self->categories_visible_to($viewer, $self->editable_categories)}) {
    push @categories, $cat->json_reference;
  }
  $values->{categories} = \@categories if @categories;

  # C!s spent (cools given to others)
  $values->{cools_spent} = $self->numcools;

  return $values;
}

sub numwriteups
{
  my ($self) = @_;
  return $self->VARS->{numwriteups} || 0;
}

# How many writeups they have, counted. numwriteups is the saved figure, which leaves out those in maintenance
# nodes.
method writeup_count
{
  return $writeup_count //= int($self->DB->sqlSelect('COUNT(*)', 'node',
    'author_user='.int($self->node_id).' AND type_nodetype='.int($self->DB->getType('writeup')->{node_id})) || 0);
}

# Save how many writeups they have, now that one has come or gone. Their level depends on it. Returns the number.
method recount_writeups
{
  undef $writeup_count;
  my $where = 'author_user = ' . int($self->node_id) . ' AND type_nodetype = ' . int($self->DB->getType('writeup')->{node_id});
  if (my @uncounted = @{$self->maintenance_writeups})
  {
    $where .= ' AND node_id NOT IN (' . join(',', @uncounted) . ')';
  }
  my $count = int($self->DB->sqlSelect('COUNT(*)', 'node', $where) || 0);

  my $settings = $self->VARS;
  if (int($settings->{numwriteups} || 0) != $count)
  {
    $settings->{numwriteups} = $count;
    $self->set_vars($settings);
  }
  if (int($self->NODEDATA->{numwriteups} || 0) != $count)
  {
    $self->NODEDATA->{numwriteups} = $count;
    $self->DB->update_node_except_balances($self->NODEDATA, -1);
  }
  return $count;
}

# What New Writeups lists for them: the most recent, leaving out for all but editors those kept out of it
# and those with a low reputation
sub new_writeups
{
  my ($self, $limit) = @_;
  my $is_editor = $self->is_editor;
  return $self->_recent_writeups($limit || 40, sub { my ($wu) = @_; return $is_editor || (!$wu->{notnew} && !$wu->{is_junk}) });
}

# What New Logs lists: recent logs, with the ones kept out of New Writeups, which is where daylogs start (#3350)
sub new_logs
{
  my ($self, $limit) = @_;
  my $is_editor = $self->is_editor;
  return $self->_recent_writeups($limit || 20, sub { my ($wu) = @_; return $wu->{is_log} && ($is_editor || !$wu->{is_junk}) });
}

# The first $limit recent writeups that $wanted accepts, less those by authors they hide
sub _recent_writeups
{
  my ($self, $limit, $wanted) = @_;

  my $recent = $self->DB->stashData('newwriteups');
  return [] unless ref $recent eq 'ARRAY';

  my %hidden = $self->is_guest ? () : map { $_ => 1 } (($self->VARS->{unfavoriteusers} // '') =~ /(\d+)/g);
  my @list;
  foreach my $wu (@$recent)
  {
    last if @list >= $limit;
    next if $wu->{author} && $hidden{$wu->{author}{node_id}};
    next unless $wanted->($wu);
    $wu->{$_} = $wu->{$_} ? \1 : \0 foreach qw(is_junk notnew is_log);
    push @list, $wu;
  }

  unless ($self->is_guest)
  {
    my $voted = $self->voted_on(map { $_->{node_id} } @list);
    $_->{hasvoted} = $voted->{$_->{node_id}} ? \1 : \0 foreach @list;
  }
  return \@list;
}

# Who they are, from what their profile shows everyone: writeups, when they joined, and their bio
sub metadescription
{
  my ($self) = @_;

  my $count = $self->writeup_count;
  my $written = $count == 1 ? '1 writeup' : "$count writeups";
  1 while $written =~ s/^(\d+)(\d{3})/$1,$2/;
  my ($year) = (Everything::Dates->iso_if_known($self->createtime) // '') =~ /^(\d{4})/;
  my $who = $self->title . ($year ? " has been a member of Everything2 since $year" : ' is a member of Everything2');
  $who .= $count ? ", with $written." : '.';
  return $self->excerpt(join(' ', grep { length } $who, $self->plain_text($self->NODEDATA->{doctext})));
}

sub lasttime
{
  my ($self) = @_;
  return $self->NODEDATA->{lasttime};
}

sub experience
{
  my ($self) = @_;
  return $self->NODEDATA->{experience} || 0;
}

sub GP
{
  my ($self) = @_;
  return int($self->NODEDATA->{GP} || 0);
}

sub mission
{
  my ($self) = @_;
  return $self->VARS->{mission};
}

sub motto
{
  my ($self) = @_;
  return $self->VARS->{motto};
}

sub employment
{
  my ($self) = @_;
  return $self->VARS->{employment};
}

sub specialties
{
  my ($self) = @_;
  return $self->VARS->{specialties};
}

sub numcools
{
  my ($self) = @_;
  my $numcools = $self->DB->sqlSelect("count(*) as numcools","coolwriteups","cooledby_user=".$self->NODEDATA->{node_id});
  return $numcools;
}

sub is_guest
{
  my ($self) = @_;
  return $self->node_id == $self->CONF->guest_user ? 1 : 0;
}

# Whether they may read a node, given as the object or its id: what its type's readers may, and what its own class
# says of it (drafts, discussions, collaborations)
sub may_read
{
  my ($self, $node) = @_;
  $node = $self->APP->node_by_id($node // 0) unless blessed $node;
  return $node && $node->can_read_node($self) ? 1 : 0;
}

# The usergroup whose members have each role
my %ROLES = (
  admin     => 'gods',
  editor    => 'Content Editors',
  chanop    => 'chanops',
  developer => 'edev',
  clientdev => 'clientdev',
  sheriff   => 'sheriffs',
  publisher => 'thepub',
);

# May they act as one of these? Takes a role's name, or a group (its node or its row) for whatever its
# members may do. Admins may act as anything; the guest account as nothing.
sub has_role
{
  my ($self, $role) = @_;
  return $self->_is_approved($role) if !defined $role || ref $role;

  my $title = $ROLES{$role} or Carp::croak("there's no role called '$role'");
  return 0 if $self->is_guest;
  return 1 if $self->DB->isGod($self->NODEDATA);
  return $role eq 'admin' ? 0 : $self->in_group($title);
}

# Are they a member? Being an admin doesn't count, so this is the one for badges and lists of who is what.
# Takes the group's title, its node or its row.
sub in_group
{
  my ($self, $group) = @_;
  $group = $self->DB->getNode($group, 'usergroup') if defined $group && !ref $group;
  return $self->_is_approved($group, 'nogods');
}

sub _is_approved
{
  my ($self, $group, @nogods) = @_;
  return 0 if !$group || $self->is_guest;
  $group = $group->NODEDATA if blessed($group);
  return $self->DB->isApproved($self->NODEDATA, $group, @nogods) ? 1 : 0;
}

sub is_admin  { my ($self) = @_; return $self->has_role('admin') }
sub is_editor { my ($self) = @_; return $self->has_role('editor') }
sub is_chanop { my ($self) = @_; return $self->has_role('chanop') }

# These two are about membership: has_role('developer') is the one that lets admins in as well
sub is_developer { my ($self) = @_; return $self->in_group('edev') }
sub is_clientdev { my ($self) = @_; return $self->in_group('clientdev') }

# What they're suspended from, if it's $kind (the title of a sustype: chat, vote, writeup ...): the row, whose
# `ends` isn't set if it's for good. One that's over is forgotten here.
sub is_suspended
{
  my ($self, $kind) = @_;
  my $row = $self->DB->sqlSelectHashref('*', 'suspension', $self->_suspension($kind) // return);
  return unless $row && $row->{suspension_id};

  my $ends = defined $row->{ends} ? Everything::Dates->epoch($row->{ends}) : 0;
  return $row if !$ends || $ends > time;
  $self->unsuspend($kind);
  return;
}

# For good, unless $seconds is given. $by is a user's id.
sub suspend
{
  my ($self, $kind, $by, $seconds) = @_;
  my $sustype = $self->APP->node_by_name($kind, 'sustype') or return;
  $self->unsuspend($kind);
  return $self->DB->sqlInsert('suspension', { suspension_user => $self->node_id, suspension_sustype => $sustype->node_id,
    suspendedby_user => $by, $seconds ? (ends => Everything::Dates->stored(time + $seconds)) : () });
}

sub unsuspend
{
  my ($self, $kind) = @_;
  return $self->DB->sqlDelete('suspension', $self->_suspension($kind) // return);
}

sub _suspension
{
  my ($self, $kind) = @_;
  my $sustype = $self->APP->node_by_name($kind, 'sustype') or return;
  return 'suspension_user=' . int($self->node_id) . ' AND suspension_sustype=' . int($sustype->node_id);
}

# On the Node Forbiddance page: they may not publish, or create categories and registries
sub is_forbidden
{
  my ($self) = @_;
  my $id = int($self->node_id || 0) or return 0;
  return $self->DB->sqlSelect('nodelock_node', 'nodelock', "nodelock_node=$id") ? 1 : 0;
}

# The accounts with the SQL console (Everything::API::sqlprompt checks the same two names itself). Only they
# change each other's password, email address or name. $title is for asking about a name nobody has yet.
sub has_sql_console
{
  my ($self, $title) = @_;
  return ($title // $self->title // '') =~ /\A(?:jaybonci|root)\z/i ? 1 : 0;
}

# Whether $viewer may see when they were last here. They and editors always may, and everybody else unless
# they've chosen "Don't tell anyone when I was last here" (hidelastseen).
sub shows_lasttime_to
{
  my ($self, $viewer) = @_;
  return 1 if $viewer && !$viewer->is_guest && ($viewer->node_id == $self->node_id || $viewer->is_editor);
  return $self->VARS->{hidelastseen} ? 0 : 1;
}

# Cloaked members aren't shown in Other Users, except to those who can see through it
sub can_cloak
{
  my ($self) = @_;
  return $self->level >= 10 || $self->is_editor || $self->parameter('cancloak') ? 1 : 0;
}

sub set_cloaked
{
  my ($self, $cloaked) = @_;
  my $settings = $self->VARS;
  $settings->{visible} = $cloaked ? 1 : 0;
  $self->set_vars($settings);
  return $self->DB->sqlUpdate('room', { visible => $settings->{visible} }, 'member_user=' . $self->node_id);
}

# Whether they've asked not to get messages from this member or usergroup
sub ignores_messages_from
{
  my ($self, $id) = @_;
  return $self->DB->sqlSelect('messageignore_id', 'messageignore',
    'messageignore_id=' . int($self->node_id) . ' AND ignore_node=' . int($id)) ? 1 : 0;
}

# What they've bookmarked, in the order they've put it, or else by title
# The ones the viewer can open. Most are writeups, e2nodes and people, which anyone can.
sub bookmarks
{
  my ($self, $viewer) = @_;
  $viewer = $self->APP->node_by_id($self->CONF->guest_user) unless blessed($viewer) && $viewer->can('may_read');
  my $linktype = $self->APP->node_by_name('bookmark', 'linktype') or return [];
  my %open_to_all = map { $self->DB->getType($_)->{node_id} => 1 } qw(writeup e2node user);
  my $rows = $self->DB->{dbh}->selectall_arrayref('SELECT to_node, type_nodetype FROM links JOIN node ON node_id = to_node
    WHERE from_node = ? AND linktype = ? ORDER BY food, title', undef, $self->node_id, $linktype->node_id) || [];
  return [ map { $self->reference_to($_->[0]) } grep { $open_to_all{$_->[1]} || $viewer->may_read($_->[0]) } @$rows ];
}

# Where their homenode picture is, or an empty string. imgsrc is "/name", or "/name?v=<upload time>" since
# #4643: the version changes the address on each upload, so browsers don't keep the old one. The oldest hold
# the path it was uploaded to, "images/userincoming/name.jpg", but the picture is stored under the name alone.
sub image_url
{
  my ($self) = @_;
  my $imgsrc = $self->NODEDATA->{imgsrc} // '';
  return '' unless length $imgsrc;
  $imgsrc =~ s{\Aimages/(?:.*/)?([^/]+)\.\w+\z}{$1};
  $imgsrc = "/$imgsrc" unless $imgsrc =~ m{^/};
  return 'https://s3-us-west-2.amazonaws.com/' . $self->CONF->homenode_image_host . $imgsrc;
}

# What Gravatar knows them by: the MD5 of an address made from their name
sub gravatar_md5
{
  my ($self) = @_;
  return Digest::MD5::md5_hex(Encode::encode('UTF-8', lc $self->title . '@chat.everything2.com'));
}

# Note the address of this request, once a day, when it isn't the one they had last time
sub log_ips
{
  my ($self) = @_;
  return if $self->is_guest;
  my $address = Everything::ClientAddress->current;
  my $settings = $self->VARS;
  return if !$address || ($settings->{ipaddy} // '') eq $address;
  $settings->{ipaddy} = $address;

  my ($had) = $self->DB->{dbh}->selectrow_array('SELECT 1 FROM iplog WHERE iplog_user=? AND iplog_ipaddy=?
    AND iplog_time > DATE_SUB(NOW(), INTERVAL 24 HOUR) LIMIT 1', {}, $self->node_id, $address);
  $self->DB->sqlInsert('iplog', { iplog_user => $self->node_id, iplog_ipaddy => $address }) unless $had;
  $settings->{infected} = 1 if Everything::ClientAddress->is_infected($address);
  return;
}

# Changing their email address. The new one gets a link, and they keep the old one until it's followed. The link
# has a random token: only its SHA-256 is kept (in user.validationkey, which the tomb and the XML exports treat as
# a credential), with the new address and when the link stops working in their settings. One change waits at a
# time, and asking again replaces it.
my $EMAIL_LINK_HOURS = 48;

# The one waiting: { email, expiry }, or undef if there isn't one or it's too late for it
sub pending_email
{
  my ($self) = @_;
  my $settings = $self->VARS;
  return unless length($settings->{pending_email} // '') && ($settings->{pending_email_expiry} // 0) > time;
  return { email => $settings->{pending_email}, expiry => int $settings->{pending_email_expiry} };
}

# Why they can't move to an address, or undef if they can: { code, message, reason }. These are the checks sign up
# makes: format and length, the spam domain setting, a locked account's address. The message is for them, and
# the reason (for the security log) says which check it was.
sub email_change_problem
{
  my ($self, $email) = @_;
  if (my $problem = $self->email_problem($email))
  {
    return { code => 'invalid_email', message => $problem, reason => 'invalid address' };
  }
  my $refused = q{That email address can't be used. Please contact support if you need help.};
  if (my $domain = $self->spam_email_domain($email))
  {
    return { code => 'email_spam', message => $refused, reason => "spam domain $domain" };
  }
  my $locked = $self->locked_with_email($email);
  if ($locked && $locked->node_id != $self->node_id)
  {
    return { code => 'email_locked', message => $refused, reason => 'address of locked user [' . $locked->title . '[user]]' };
  }
  return;
}

# The account as the database has it now, not this copy of it: the next three change that one
sub _account_now
{
  my ($self) = @_;
  return $self->APP->get_blessed_node($self->DB->getNodeById($self->node_id, 'force'));
}

# Send the link. Returns the change now waiting.
sub request_email_change
{
  my ($self, $email) = @_;
  my $account = $self->_account_now;
  my $token = Everything::Random::random_hex(32);

  $account->NODEDATA->{validationkey} = Digest::SHA::sha256_hex($token);
  $self->DB->updateNode($account->NODEDATA, -1);
  my $settings = $account->VARS;
  $settings->{pending_email} = $email;
  $settings->{pending_email_expiry} = time + $EMAIL_LINK_HOURS * 3600;
  $account->set_vars($settings);

  my $server = $self->CONF->canonical_web_server;
  my $link = "https://$server/title/Settings?confirm_email=$token#profile";
  my $name = Everything::Markup->escape_outside_links($account->title);
  Everything::Mail->send($email, {
    subject => 'Confirm your new Everything2 email address',
    body => qq{<p>$name,</p>\n}
      . qq{<p>Someone, hopefully you, asked to change the email address of the account $name at $server to this address. }
      . qq{To confirm it, follow this link and sign in if asked:</p>\n}
      . qq{<p><a href="$link">$link</a></p>\n}
      . qq{<p>The link works for $EMAIL_LINK_HOURS hours. Until it's followed, the account keeps its current address. }
      . qq{If you didn't ask for this, you can ignore this message.</p>\n}
      . qq{<p>The Everything2 Staff<br>$server</p>},
  });

  return { email => $email, expiry => $settings->{pending_email_expiry} };
}

# Forget the one waiting. Returns whether there was one.
sub cancel_email_change
{
  my ($self) = @_;
  my $account = $self->_account_now;
  my $settings = $account->VARS;
  my $had = exists $settings->{pending_email};
  delete @$settings{qw(pending_email pending_email_expiry)};
  $account->set_vars($settings) if $had;
  if (length($account->NODEDATA->{validationkey} // ''))
  {
    $account->NODEDATA->{validationkey} = '';
    $self->DB->updateNode($account->NODEDATA, -1);
  }
  return $had;
}

# They've followed the link: move to the new address if $token is the one sent for it. The address is checked
# again, as the spam setting or a lock may have changed since. The old address is told, and the link stops
# working. Returns { state => 'confirmed', old, email }, or { state => 'none', 'expired', 'invalid' or
# 'refused', ... }.
sub confirm_email_change
{
  my ($self, $token) = @_;
  my $account = $self->_account_now;
  my ($row, $settings) = ($account->NODEDATA, $account->VARS);

  return { state => 'none' } unless length($settings->{pending_email} // '');
  my $stored = $row->{validationkey} // '';
  return { state => 'invalid' }
    unless length($token // '') && $token =~ /\A[0-9a-f]{64}\z/
      && length($stored) && Digest::SHA::sha256_hex($token) eq $stored;
  if (($settings->{pending_email_expiry} // 0) <= time)
  {
    $self->cancel_email_change;
    return { state => 'expired' };
  }

  my $email = $settings->{pending_email};
  if (my $problem = $self->email_change_problem($email))
  {
    $self->cancel_email_change;
    return { state => 'refused', %$problem };
  }

  my $old = $row->{email} // '';
  $row->{email} = $email;
  $row->{validationkey} = '';
  $self->DB->updateNode($row, -1);
  delete @$settings{qw(pending_email pending_email_expiry)};
  $account->set_vars($settings);

  if (length $old && lc($old) ne lc($email))
  {
    my $server = $self->CONF->canonical_web_server;
    my $name = Everything::Markup->escape_outside_links($account->title);
    Everything::Mail->send($old, {
      subject => 'Your Everything2 email address was changed',
      body => qq{<p>$name,</p>\n}
        . qq{<p>The email address of the account $name at $server was just changed, and this address will no longer get its mail. }
        . qq{If you didn't make this change, please write to accounthelp\@everything2.com.</p>\n}
        . qq{<p>The Everything2 Staff<br>$server</p>},
    });
  }

  return { state => 'confirmed', old => $old, email => $email };
}

# May they publish writeups? Not while they're on Node Forbiddance or suspended from writing.
sub can_publish
{
  my ($self) = @_;
  return 0 if $self->is_guest || $self->is_forbidden;
  return $self->is_suspended('writeup') ? 0 : 1;
}

# The accounts they may publish as, giving up the credit: [{title, node_id}], everyone first, then by name.
# That's open from level 1, Virgil to E2docs and the site's own accounts to editors.
sub publish_as_accounts
{
  my ($self) = @_;
  return [] if $self->is_guest || $self->level < 1;

  my @names;
  push @names, 'Virgil' if $self->has_role(scalar $self->DB->getNode('E2Docs', 'usergroup'));
  push @names, 'Webster 1913', 'EDB', 'Klaproth', 'Cool Man Eddie' if $self->is_editor;

  my @accounts = grep { $_ } map { scalar $self->DB->getNode($_, 'user') } 'everyone', sort { lc $a cmp lc $b } @names;
  return [map { { title => $_->{title}, node_id => $_->{node_id} } } @accounts];
}

# That account's id if they may publish as it, or 0
sub can_publish_as
{
  my ($self, $title) = @_;
  my ($account) = grep { $_->{title} eq ($title // '') } @{$self->publish_as_accounts};
  return $account ? $account->{node_id} : 0;
}

sub votesleft
{
  my ($self) = @_;
  return $self->NODEDATA->{votesleft};
}

sub message_forward_to
{
  my ($self) = @_;

  return unless $self->NODEDATA->{message_forward_to};
  return $self->APP->node_by_id($self->NODEDATA->{message_forward_to});
}

sub coolsleft
{
  my ($self) = @_;
  return int($self->VARS->{cools} || 0);
}

# Send $text, as one line, to somebody or a usergroup: a node, an id or a name, or a list of those. In a name an
# underscore can be a space. It follows their forwarding, and doesn't reach whoever ignores this user. Takes
# online_only (only if they're here now, or take those when they aren't) and bypass_membership (a usergroup takes it
# from somebody who isn't in it). Returns { success => 1, sent_to => [names], errors => [...] or undef } or
# { success => 0, error, errors }.
#
# The Message form sends by deliver_message instead (API/messages.pm), which keeps line breaks.
sub send_message
{
  my ($self, $to, $text, %how) = @_;
  return { success => 0, error => 'No message provided' } unless length($text // '');
  return { success => 0, error => 'No recipients provided' } unless defined $to;

  $text =~ s/\s+/ /g;
  $text =~ s/^ | $//g;
  return { success => 0, error => 'Message only contains whitespace' } unless length $text;

  my (@sent_to, @errors);
  foreach my $recipient (ref $to eq 'ARRAY' ? @$to : $to)
  {
    my $called = blessed($recipient) ? $recipient->title : $recipient;
    my $member = $self->_message_recipient($recipient);
    if (!_takes_messages($member)) { push @errors, "Recipient not found: $called"; next }

    if (my $forward_to = $member->NODEDATA->{message_forward_to}) {
      $member = $self->APP->node_by_id($forward_to);
      if (!_takes_messages($member)) { push @errors, "Forward target not found for $called"; next }
    }

    if ($member->isa('Everything::Node::usergroup')) {
      my $result = $member->send_to_members($self, $text, %how);
      push @errors, $result->{error} unless $result->{success};
      push @sent_to, @{$result->{sent_to} || []};
      push @errors, map { "$_ is ignoring you" } @{$result->{blocked_by} || []};
      next;
    }

    if ($member->ignores_messages_from($self->node_id)) { push @errors, $member->title . ' is ignoring you'; next }
    next if $how{online_only} && !$member->takes_online_only;

    my $row = { msgtext => ($how{online_only} ? 'OnO: ' : '') . $text, author_user => $self->node_id, archive => 0 };
    $self->DB->sqlInsert('message', { %$row, for_user => $member->node_id, for_usergroup => 0 });
    $self->DB->sqlInsert('message_outbox', $row);
    push @sent_to, $member->title;
  }

  return { success => 0, error => 'No messages sent', errors => \@errors } unless @sent_to;
  return { success => 1, sent_to => \@sent_to, errors => (@errors ? \@errors : undef) };
}

sub _message_recipient
{
  my ($self, $recipient) = @_;
  return $recipient if blessed($recipient);
  return $self->APP->node_by_id($recipient) if defined $recipient && $recipient =~ /^\d+$/;

  my $name = $recipient // '';
  my $spaced = $name =~ s/_/ /gr;
  foreach my $type (qw(user usergroup)) {
    my $node = $self->APP->node_by_name($name, $type) || $self->APP->node_by_name($spaced, $type);
    return $node if $node;
  }
  return;
}

# An id can be anything's
sub _takes_messages
{
  my ($node) = @_;
  return $node && ($node->isa('Everything::Node::user') || $node->isa('Everything::Node::usergroup')) ? 1 : 0;
}

# Whether a message for people who are here now (/msg?) reaches them: they are, or they want those anyway
sub takes_online_only
{
  my ($self) = @_;
  return $self->is_online || $self->VARS->{getofflinemsgs} ? 1 : 0;
}

sub deliver_message
{
  my ($self, $messagedata) = @_;

  # Handle message forwarding - if this user forwards messages to another,
  # recursively call deliver_message on the target
  if (my $forward_to = $self->message_forward_to) {
    # Who and which groups it has been through on its way here, so it can't go round in a circle
    my %through = (%{ $messagedata->{through} || {} }, $self->node_id => 1);
    if ($through{$forward_to->node_id}) {
      return {"errors" => 1, "errortext" => ["Message forwarding recursion limit reached"]};
    }
    return $forward_to->deliver_message({ %$messagedata, through => \%through });
  }

  # Check if recipient is ignoring sender
  my $ignoring = $self->DB->sqlSelect(
    'COUNT(*)',
    'messageignore',
    'messageignore_id='.$self->node_id.' AND ignore_node='.$messagedata->{from}->node_id
  );
  if ($ignoring) {
    return {"ignores" => 1};
  }

  # Insert message in recipient's inbox
  $self->DB->sqlInsert("message",{
    "author_user" => $messagedata->{from}->node_id,
    "for_user" => $self->node_id,
    "msgtext" => $messagedata->{message},
    "for_usergroup" => $messagedata->{for_usergroup} || 0,
    "archive" => 0
  });

  # Note: Outbox entry is created in API::messages::create, not here
  # This allows one outbox entry per send operation, not per recipient

  return {"successes" => 1};
}

sub is_online
{
  my ($self) = @_;
  
  my $count = $self->DB->sqlSelect("count(*)","room","member_user=".$self->node_id);
  return $count;
}

sub locked
{
  my ($self) = @_;
  return $self->NODEDATA->{acctlock};
}

sub salt
{
  my ($self) = @_;
  return $self->NODEDATA->{salt};
}

sub passwd
{
  my ($self) = @_;
  return $self->NODEDATA->{passwd};
}

sub sanctity
{
  my ($self) = @_;
  return int($self->NODEDATA->{sanctity} || 0);
}

sub style
{
  my ($self) = @_;

  my $userstyle = $self->VARS->{userstyle};
  my $default = $self->APP->node_by_name($self->CONF->default_style,"stylesheet");

  unless($userstyle)
  {
    return $default;
  }

  $userstyle = $self->APP->node_by_id($userstyle);

  if($userstyle and $userstyle->type->title eq "stylesheet" and $userstyle->is_theme)
  {
    return $userstyle;
  }

  return $default;
}

sub customstyle
{
  my ($self) = @_;

  return ($self->VARS->{customstyle})?($self->VARS->{customstyle}):(undef);
}

sub nodelets
{
  my ($self) = @_;
  my $output = [];
  my $nodeletids;

  # Check is_guest FIRST to ensure consistent guest experience
  # (guest_front_page sets VARS->{nodelets} which would override config)
  if($self->is_guest){
    $nodeletids = $self->CONF->guest_nodelets;
  }elsif($self->VARS->{nodelets})
  {
    $nodeletids = [split(",",$self->VARS->{nodelets})];
  }else{
    # User has no nodelets configured - persist default nodelets to VARS
    $nodeletids = $self->CONF->default_nodelets;
    my $VARS = $self->VARS;
    $VARS->{nodelets} = join(",", @$nodeletids);
    $self->set_vars($VARS);
  }

  foreach my $n (@$nodeletids)
  {
    my $nodelet = $self->APP->node_by_id($n);
    next unless $nodelet;
    push @$output, $nodelet;
  }

  return $output;
}

# The level their XP and writeups have reached (the "level experience" and "level writeups" settings), unless
# they've been given one with the level_override parameter
sub level
{
  my ($self) = @_;
  my $row = $self->NODEDATA;
  return $row->{level} if $row->{level};
  return 0 if $self->is_guest;

  my $given = $self->parameter('level_override');
  return $given if $given;

  return $self->level_for($self->experience, $self->numwriteups);
}

# The level that so much XP and so many writeups make
sub level_for
{
  my ($class, $has_xp, $has_writeups) = @_;
  my ($xp, $writeups) = map { $class->_level_setting($_) } qw(experience writeups);
  my $level = 0;
  for (my $i = 1; exists $xp->{$i}; $i++)
  {
    $level = $i if $has_xp >= $xp->{$i} && $has_writeups >= $writeups->{$i};
  }
  return $level;
}

sub leveltitle
{
  my ($self) = @_;
  return $self->_level_setting('titles')->{$self->level || 0};
}

# What each level needs or brings: { level => value }, from the setting "level $kind"
sub _level_setting
{
  my ($self, $kind) = @_;
  return Everything::Settings->named("level $kind");
}

# Votes or C!s a day at their level. Undef if the level doesn't say.
sub _daily
{
  my ($self, $kind) = @_;
  my $number = $self->_level_setting($kind)->{$self->level || 0} // '';
  return $number =~ /^\d+$/ ? int $number : undef;
}

# Give them the day's votes and C!s, the first time they're seen that day. They have none while they're
# suspended from voting or from C!s.
sub refill_votes_and_cools
{
  my ($self) = @_;
  return if $self->is_guest;

  my ($row, $settings) = ($self->NODEDATA, $self->VARS);
  my $had = $row->{votesleft} // 0;
  my $today = (split ' ', $row->{lasttime} // '')[0] // '';
  unless (defined $settings->{votetime} && $settings->{votetime} eq $today)
  {
    $row->{level} = undef;
    $row->{level} = $self->level;
    my ($votes, $cools) = map { $self->_daily($_) } qw(votes cools);
    $row->{votesleft} = $votes if defined $votes;
    $settings->{cools} = $cools if defined $cools;
    $settings->{votesrefreshed} = ($settings->{votesrefreshed} || 0) + 1;
    $settings->{votetime} = $today;

    # Saved with the votes, not at the end of the page: a request that stops before then (a HEAD, a
    # redirect) has had today's refill too
    $self->set_vars($settings);
  }

  $row->{votesleft} = 0 if $self->is_suspended('vote');
  $settings->{cools} = 0 if $self->is_suspended('cool');

  # Saved here: the settings save at the end of the page leaves the member's balances alone
  return if ($row->{votesleft} // 0) == $had;
  $self->DB->sqlUpdate('user', { votesleft => int($row->{votesleft} || 0) }, 'user_id=' . int($self->node_id)) or return;
  $self->_balance_changed;
  return;
}

# Give them XP, GP, votes and so on, or take some with a negative number. Each says whether it worked.
sub add_xp       { my ($self, $n) = @_; return $self->_add(experience => $n) }
sub add_votes    { my ($self, $n) = @_; return $self->_add(votesleft => $n) }
sub add_sanctity { my ($self, $n) = @_; return $self->_add(sanctity => $n) }

# Somebody who has opted out of GP keeps what they have, unless $regardless
sub add_gp
{
  my ($self, $n, $regardless) = @_;
  return 0 if $self->gp_optout && !$regardless;
  return $self->_add(GP => $n);
}

sub add_karma
{
  my ($self, $n) = @_;
  my $added = $self->_add(karma => $n);
  Everything::Achievements->check($self->node_id, 'karma') if $added && $n > 0;
  return $added;
}

# C!s to spend are in their settings. Returns how many they have now.
sub add_cools
{
  my ($self, $n) = @_;
  my $settings = $self->VARS;
  my $cools = $self->coolsleft + $n;
  $settings->{cools} = $cools > 0 ? $cools : 0;
  $self->set_vars($settings);
  return $settings->{cools};
}

# The database does the adding, and no other column is written. updateNode would write back every column
# where this worker's copy differs from the database, and somebody being rewarded is often busy elsewhere:
# it could undo what they just spent, or lose one of two rewards arriving together.
sub _add
{
  my ($self, $column, $amount) = @_;
  my ($DB, $id) = ($self->DB, int($self->node_id || 0));
  $amount = int($amount || 0);
  return 0 unless $id;
  return 1 unless $amount;

  $DB->sqlUpdate('user', { "-$column" => "$column + ($amount)" }, "user_id=$id") or return 0;
  my ($now) = $DB->sqlSelect($column, 'user', "user_id=$id");
  return 0 unless defined $now;
  $self->NODEDATA->{$column} = $now;
  $self->_balance_changed;
  return 1;
}

# Every worker reloads them. This worker keeps its cached copy only if that's the one updated here.
sub _balance_changed
{
  my ($self) = @_;
  my ($cache, $row) = ($self->DB->getCache, $self->NODEDATA);
  my $cached = $cache->getCachedNodeById($self->node_id);
  if ($cached && $cached == $row)
  {
    $cache->bumpVersionAndRecache($row);
  }
  else
  {
    $cache->incrementGlobalVersion($self->DB->getNodeById($self->node_id, 'light'));
    $cache->removeNode($cached) if $cached;
  }
  return;
}

# Which of these writeups they've voted on, asked in one query: { writeup_id => 1 }
sub voted_on
{
  my ($self, @writeup_ids) = @_;
  return {} unless @writeup_ids;
  my $voted = $self->DB->{dbh}->selectcol_arrayref(
    'SELECT vote_id FROM vote WHERE voter_user=? AND vote_id IN (' . join(',', ('?') x @writeup_ids) . ')',
    undef, $self->node_id, @writeup_ids);
  return { map { $_ => 1 } @{$voted || []} };
}

# The "level factor" of the old merit system: 1 for most, lower the further their merit is above the average
sub level_factor
{
  my ($self) = @_;
  my $row = $self->NODEDATA;
  return 1 if ($row->{numwriteups} || 0) < 25;
  return $row->{HRLF} if $row->{HRLF};

  my $everyone = Everything::Settings->named('hrstats');
  return 1 unless $row->{merit} > $everyone->{mean};
  return 1 / (2 - exp(-(($row->{merit} - $everyone->{mean})**2) / (2 * $everyone->{stddev}**2)));
}

sub infravision
{
  my ($self) = @_;
  # Infravision = the ability to see cloaked (invisible) users. Editors and
  # chanops have it implicitly, on top of anyone who's set the infravision
  # user var. This accessor is the single source of truth — the Other Users
  # nodelet historically did this `editor || chanop || var` check inline while
  # the tickers / finger / API session only consulted the var, so editors
  # could see cloaked users in the nodelet but nowhere else (#3389). Centralize
  # it here so every caller (other_users_xml_ticker, everything_finger,
  # API::sessions) is consistent.
  return 1 if $self->VARS->{infravision};
  return 1 if $self->is_editor || $self->is_chanop;
  return 0;
}

sub newxp
{
  my ($self, $dontupdate) = @_;

  # Negative here is okay
  return $self->remembered_change($self->VARS, 'oldexp', $self->experience, $dontupdate);
}

sub gp
{
  my ($self) = @_;
  return $self->NODEDATA->{GP} || 0;
}

sub newgp
{
  my ($self, $dontupdate) = @_;

  my $difference = $self->remembered_change($self->VARS, 'oldGP', $self->gp, $dontupdate);
  $difference = 0 if $difference < 0;
  return $difference;
}

# How much one of a member's numbers (experience, GP) has changed since it was last remembered in
# $settings->{$key} (oldexp, oldGP), for the "You gained" messages. Remembers the current value, unless $keep.
#
# A remembered 0 comes back from the stored settings as "" (false values are stored as a space), so a blank
# counts as 0. A value that was never remembered, or isn't a number, is remembered now and counts as no
# change, so a member's whole balance is never reported as a gain.
sub remembered_change
{
  my ($class, $settings, $key, $current, $keep) = @_;
  $current = int($current || 0);

  my $old = $settings->{$key};
  $old = 0 if defined $old && $old =~ /\A\s*\z/;
  my $known = defined $old && $old =~ /\A-?\d+\z/;

  $settings->{$key} = $current unless $known && $keep;
  return $known ? $current - $old : 0;
}

sub xp_to_level
{
  my ($self) = @_;

  my $LVLS = $self->_level_setting('experience');
  my $lvl = $self->level+1;

  my $to_lvl = 0;
  if($LVLS->{$lvl})
  {
    $to_lvl = ($LVLS->{$lvl} - $self->experience);
    $to_lvl = 0 if $to_lvl < 0;
  }

  return $to_lvl;
}

sub writeups_to_level
{
  my ($self) = @_;

  my $WRPS = $self->_level_setting('writeups');
  my $lvl = $self->level+1;

  my $to_lvl = 0;
  if($WRPS->{$lvl})
  {
    $to_lvl = ($$WRPS{$lvl} - $self->numwriteups);
    $to_lvl = 0 if $to_lvl < 0;
  }
  return $to_lvl;
}

sub message_ignores
{
  my ($self) = @_;

  return $self->ignoring_messages_from(1);
}

sub ignoring_messages_from
{
  my ($self, $json) = @_;

  my $csr = $self->DB->sqlSelectMany("*","messageignore","messageignore_id=".$self->node_id." ORDER BY messageignore_id");
  my $records = [];

  while(my $row = $csr->fetchrow_hashref())
  {
    my $node = $self->APP->node_by_id($row->{ignore_node});
    next unless $node;

    if($json)
    {
      push @$records, $node->json_reference;
    } else {
      push @$records, $node;
    }
  }

  return $records;
}

sub messages_ignored_by
{
  my ($self, $json) = @_;

  my $csr = $self->DB->sqlSelectMany("*","messageignore","ignore_node=".$self->node_id." ORDER BY messageignore_id");
  my $records = [];

  while(my $row = $csr->fetchrow_hashref())
  {
    my $node = $self->APP->node_by_id($row->{messageignore_id});
    next unless $node;
    if($json)
    {
      push @$records, $node->json_reference;
    } else {
      push @$records, $node;
    }
  }

  return $records;
}

sub set_message_ignore
{
  my ($self, $ignore_id, $state) = @_;

  my $ignore = $self->DB->getNodeById($ignore_id);
  return unless $ignore;

  if($state)
  {
    if(my $struct = $self->is_ignoring_messages($ignore->{node_id}))
    {
      return $struct;
    }else{
      $self->DB->sqlInsert('messageignore',{'messageignore_id' => $self->node_id, "ignore_node" => $ignore->{node_id}});
      return $self->reference_to($ignore->{node_id});
    }
  }else{
    $self->DB->sqlDelete('messageignore','messageignore_id='.$self->node_id." and ignore_node=$ignore->{node_id}");
    return [$ignore->{node_id}];
  }

}

sub is_ignoring_messages
{
  my ($self, $ignore) = @_;

  my $ignorestruct = $self->DB->sqlSelectHashref('*','messageignore',"messageignore_id=".$self->node_id." and ignore_node=".int($ignore));

  if($ignorestruct)
  {
    return $self->APP->node_by_id($ignorestruct->{ignore_node})->json_reference;
  }
}

# A user's xml carries what their homenode shows; these stay private
sub to_xml
{
  my ($self, $except) = @_;
  return $self->SUPER::to_xml([ @{ $except || [] },
    qw(realname validemail in_room infected votesleft message_forward_to acctlock karma) ]);
}

sub in_room
{
  my ($self) = @_;
  return $self->NODEDATA->{in_room};
}

# Whether they may make a room, unless they're suspended from it
sub may_create_rooms
{
  my ($self) = @_;
  return $self->level >= ($self->CONF->create_room_level || 0) || $self->is_admin || $self->is_chanop ? 1 : 0;
}

# Into a room, or outside with 0. Someone suspended from changing rooms stays put, unless $force.
sub change_room
{
  my ($self, $room_id, $force) = @_;

  return if $self->is_suspended('changeroom') and not $force;

  unless ($self->in_room == $room_id) {
    $self->NODEDATA->{in_room} = $room_id;
    $self->DB->update_node_except_balances($self->NODEDATA, -1);
  }
  $self->DB->sqlDelete('room', 'member_user=' . $self->node_id);

  return $self->list_in_room($room_id);
}

# On the list of who's in a room (the room table), as they are now
sub list_in_room
{
  my ($self, $room_id) = @_;

  my $row = {
    nick => $self->title,
    borgd => $self->VARS->{borged} ? 1 : 0,
    experience => $self->experience,
    visible => $self->VARS->{visible} || 0,
    op => $self->is_admin,
  };
  return $self->DB->sqlInsert('room', { %$row, room_id => $room_id || 0, member_user => $self->node_id }, $row);
}

sub email
{
  my ($self) = @_;
  return $self->NODEDATA->{email};
}

# Their writeups in the site's housekeeping e2nodes, as ids: those aren't counted, or shown as their latest
sub maintenance_writeups
{
  my ($self) = @_;
  my $e2nodes = join ',', map { int } @{$self->CONF->maintenance_nodes} or return [];
  return $self->DB->{dbh}->selectcol_arrayref("SELECT DISTINCT nodegroup.node_id FROM nodegroup
    JOIN node ON node.node_id = nodegroup.node_id WHERE nodegroup_id IN ($e2nodes) AND author_user = ?", undef, $self->node_id) || [];
}

# The e2nodes they created that have no writeups, by title
sub nodeshells
{
  my ($self) = @_;
  return $self->DB->{dbh}->selectall_arrayref('SELECT node_id, title FROM e2node JOIN node ON node_id = e2node_id
    WHERE createdby_user = ? AND NOT EXISTS (SELECT 1 FROM nodegroup WHERE nodegroup_id = e2node_id) ORDER BY title',
    { Slice => {} }, $self->node_id) || [];
}

# Whether they've turned on this notification in their settings
sub wants_notification
{
  my ($self, $notification_id) = @_;
  return $self->_notification_choices->{$notification_id} ? 1 : 0;
}

sub _notification_choices
{
  my ($self) = @_;
  my $settings = eval { JSON::from_json($self->VARS->{settings} || '{}') };
  my $wanted = ref $settings eq 'HASH' ? $settings->{notifications} : undef;
  return ref $wanted eq 'HASH' ? $wanted : {};
}

# The latest 10 they haven't dismissed, sent to them or to everybody with that kind turned on, newest first:
# { notified_id, text (with [bracket links]), timestamp }. A kind is only shown for so many hours. One that's no
# longer so is left out, so there can be fewer than 10.
sub notifications
{
  my ($self) = @_;
  my @kinds = grep {
    my $kind = $self->APP->node_by_id($_);
    $kind && $kind->isa('Everything::Node::notification') && $kind->may_be_seen_by($self);
  } keys %{$self->_notification_choices};

  my $id = $self->node_id;
  my $sent = $self->DB->{dbh}->selectall_arrayref('SELECT notified.notification_id, notified.args, notified.notified_id,
      UNIX_TIMESTAMP(notified.notified_time) AS notified_time,
      (hourLimit * 3600 - ? + UNIX_TIMESTAMP(notified.notified_time)) AS time_left
    FROM notified
    JOIN notification ON notification.notification_id = notified.notification_id
    LEFT JOIN notified AS dismissed ON dismissed.user_id = ? AND dismissed.reference_notified_id = notified.notified_id
      AND dismissed.is_seen = 1
    WHERE (notified.user_id = ? AND notified.is_seen = 0)
      OR (notified.user_id IN (' . (join(',', @kinds) || 0) . ') AND dismissed.is_seen IS NULL)
    HAVING time_left > 0 ORDER BY notified_id DESC LIMIT 10', { Slice => {} }, time, $id, $id) || [];

  my @notifications;
  foreach my $row (@$sent)
  {
    my $kind = $self->APP->node_by_id($row->{notification_id}) or next;
    local $SIG{__DIE__} = sub { };
    my $about = eval { JSON::from_json($row->{args}) } || {};
    my $text = $kind->text($about) // next;
    push @notifications, { notified_id => $row->{notified_id}, text => $text, timestamp => $row->{notified_time} };
  }
  return \@notifications;
}

# Take one off their list. Returns undef if there isn't one with that id, and 0 if it's not theirs to dismiss.
sub dismiss_notification
{
  my ($self, $notified_id) = @_;
  $notified_id = int($notified_id);
  my $sent = $self->DB->sqlSelectHashref('user_id, notification_id', 'notified', "notified_id = $notified_id");
  return unless $sent && $sent->{notification_id};

  if ($sent->{user_id} == $self->node_id) {
    $self->DB->sqlUpdate('notified', { is_seen => 1 }, "notified_id = $notified_id");
    return 1;
  }

  # Sent to everybody with that kind turned on: a row of their own says they've seen it
  return 0 unless exists $self->_notification_choices->{$sent->{user_id}};
  $self->DB->sqlInsert('notified', { user_id => $self->node_id, reference_notified_id => $notified_id, is_seen => 1,
    notification_id => $sent->{notification_id}, -notified_time => 'now()', args => '{}' });
  return 1;
}

# Members of Level 2 and above add things to categories, and create them, and so do editors (#4872). Which
# categories is for each one to say: its can_add_to.
sub can_add_to_categories
{
  my ($self) = @_;
  return 0 if $self->is_guest;
  return $self->is_editor || $self->level >= 2 ? 1 : 0;
}

# The usergroups whose page they can post to, as ids: the ones that take posts (the webloggables setting) and
# that they're in, or in a group of. All of them for an admin.
sub weblog_ids
{
  my ($self) = @_;
  return [] if $self->is_guest;
  my @ids = sort { $a <=> $b } grep { /\A\d+\z/ } keys %{Everything::Settings->named('webloggables') || {}};
  return \@ids if !@ids || $self->is_admin;

  my $theirs = $self->DB->{dbh}->selectcol_arrayref('WITH RECURSIVE theirs (id) AS (
      SELECT nodegroup_id FROM nodegroup WHERE node_id = ?
      UNION SELECT nodegroup_id FROM nodegroup JOIN theirs ON node_id = id)
    SELECT id FROM theirs WHERE id IN (' . join(',', @ids) . ') ORDER BY id', undef, $self->node_id);
  return [ map { int } @{$theirs || []} ];
}

# What the Usergroup Writeups nodelet shows them: the latest 15 posted to a usergroup, and the groups they can
# choose from. It's the one they last chose unless $group is given. Undef if there's no such group.
sub usergroup_writeups
{
  my ($self, $group) = @_;
  my $settings = $self->VARS;
  my @groups = map { $self->APP->node_by_id($_) || () } @{$self->weblog_ids};
  @groups = @{$self->usergroup_memberships} unless @groups;

  # edev for somebody in none
  $group ||= $self->APP->node_by_name($settings->{nodeletusergroup} || (@groups ? $groups[0]->title : 'edev'), 'usergroup');
  return unless $group;
  unshift @groups, $group unless grep { $_->node_id == $group->node_id } @groups;

  my $reference = sub { return { node_id => $_[0]->node_id, title => $_[0]->title } };
  return {
    currentGroup    => $reference->($group),
    writeups        => [ map { $reference->($_->{node}) } @{$group->weblog($self, 15)} ],
    availableGroups => [ map { $reference->($_) } @groups ],
    isRestricted    => $group->title eq 'gods' || $group->title eq 'Content Editors',
    isEditor        => $self->is_editor,
  };
}

# The latest writeups by the noders they've made favorites of
sub favorite_writeups
{
  my ($self, $limit) = @_;
  my ($favorite, $writeup) = ($self->APP->node_by_name('favorite', 'linktype'), $self->DB->getType('writeup'));
  my $ids = $self->DB->{dbh}->selectcol_arrayref('SELECT node_id FROM links JOIN node ON author_user = to_node
    WHERE linktype = ? AND from_node = ? AND type_nodetype = ? ORDER BY node_id DESC LIMIT ' . int($limit),
    undef, $favorite->node_id, $self->node_id, $writeup->{node_id}) || [];
  return [ map { $self->APP->node_by_id($_) || () } @$ids ];
}

# The usergroups they're a member of
method usergroup_memberships
{
  return $memberships //= $self->_read_memberships;
}

sub _read_memberships
{
  my ($self) = @_;
  my $groups = [];

  my $usergroup = $self->APP->node_by_name('usergroup','nodetype');

  my $csr = $self->DB->sqlSelectMany("DISTINCT(nodegroup_id)","nodegroup ng left join node n on ng.nodegroup_id=n.node_id",
    "n.type_nodetype=".$usergroup->node_id." and ng.node_id=".$self->node_id); 

  while(my $row = $csr->fetchrow_arrayref)
  {
    my $n = $self->APP->node_by_id($row->[0]);
    next unless $n;
    push @$groups, $n;
  }
  return $groups;
}

sub editable_categories
{
  my ($self) = @_;
  my $categories = [];

  my $category = $self->APP->node_by_name('category','nodetype');

  my $category_authors = [$self->node_id, $self->CONF->guest_user];  

  foreach my $ug (@{$self->usergroup_memberships})
  {
    push @$category_authors,$ug->node_id;
  }

  my $csr = $self->DB->sqlSelectMany("node_id","node",
    "author_user IN (".join(',',@$category_authors).") and type_nodetype=".
    $category->node_id);

  while(my $row = $csr->fetchrow_arrayref)
  {
    my $n = $self->APP->node_by_id($row->[0]);
    next unless $n;
    push @$categories, $n;
  }

  my $sorted_categories = [sort {$a->title cmp $b->title} @$categories];
  return $sorted_categories;
}

# Usergroups whose membership is always shown: to guests, and when a member hides their groups.
my %STAFF_USERGROUPS = map { $_ => 1 } ('gods', 'Content Editors', 'edev');

# True if this viewer sees everything on this member's homenode: the member themselves, or an admin.
sub _shows_all_to
{
  my ($self, $viewer) = @_;
  return 0 unless $viewer && !$viewer->is_guest;
  return 1 if $viewer->node_id == $self->node_id;
  return $viewer->is_admin ? 1 : 0;
}

# The usergroups this viewer may see this member belongs to. Guests, and other members when this
# member has "Don't list my usergroups on my homenode" (hidehomenodeUG) set, see only the staff
# groups. No viewer is treated as a guest.
sub usergroups_visible_to
{
  my ($self, $viewer) = @_;
  my $groups = $self->usergroup_memberships || [];
  return $groups if $self->_shows_all_to($viewer);

  my $staff_only = !$viewer || $viewer->is_guest || $self->VARS->{hidehomenodeUG};
  return $staff_only ? [ grep { $STAFF_USERGROUPS{ $_->title } } @$groups ] : $groups;
}

# The given categories, or none when this member has "Don't list my categories on my homenode"
# (hidehomenodeUC) set and the viewer is someone else.
sub categories_visible_to
{
  my ($self, $viewer, $categories) = @_;
  $categories ||= [];
  return $categories unless $self->VARS->{hidehomenodeUC};
  return $self->_shows_all_to($viewer) ? $categories : [];
}

# Votes and C!s left today against this member's daily allowance at their level, as shown on their
# own homenode ("your daily votes and C!s"). Undef when they've set hidevotedata.
sub daily_votes_and_cools
{
  my ($self) = @_;
  return if $self->VARS->{hidevotedata};

  return {
    votes_left => int($self->votesleft || 0),
    votes      => $self->_daily('votes') // 0,
    cools_left => $self->coolsleft,
    cools      => $self->_daily('cools') // 0,
  };
}

# Returns categories maintained by this user (excludes public/guest_user categories)
sub maintained_categories
{
  my ($self) = @_;
  my $categories = [];

  my $category = $self->APP->node_by_name('category','nodetype');

  # Only include user's own categories and usergroup categories, NOT guest_user
  my $category_authors = [$self->node_id];

  foreach my $ug (@{$self->usergroup_memberships})
  {
    push @$category_authors,$ug->node_id;
  }

  my $csr = $self->DB->sqlSelectMany("node_id","node",
    "author_user IN (".join(',',@$category_authors).") and type_nodetype=".
    $category->node_id);

  while(my $row = $csr->fetchrow_arrayref)
  {
    my $n = $self->APP->node_by_id($row->[0]);
    next unless $n;
    push @$categories, $n;
  }

  my $sorted_categories = [sort {$a->title cmp $b->title} @$categories];
  return $sorted_categories;
}

sub gravatar_img_url
{
  my ($self, $type, $size) = @_;

  my $base_url = "http://www.gravatar.com/avatar/";
  my $hash = Digest::MD5::md5_hex($self->email);

  if(not defined $type)
  {
    $type = '';
  }else{
    $type = "d=$type&";
  }

  if(not defined $size)
  {
    $size = 16;
  }

  $size = "s=$size";

  return $base_url.$hash.'?'.$type.$size;
}

sub karma
{
  my ($self) = @_;
  return $self->NODEDATA->{karma} || 0;
}

sub num_newwus
{
  my ($self) = @_;
  return $self->VARS->{num_newwus};
}

sub gp_optout
{
  my ($self) = @_;
  return $self->VARS->{GPoptout} || 0;
}

# What they're wearing for Halloween, to show in place of their name ('' the rest of the year, or if nothing). Links
# still go to them. Takes their settings if the caller has read them.
sub costume
{
  my ($self, $settings) = @_;
  return '' unless Everything::Dates->is_halloween;

  my $costume = ($settings || $self->VARS)->{costume} // '';
  $costume =~ s/\t//g;
  return $costume =~ /\S/ ? $costume : '';
}

# Borged: kept out of public chat for a while. The setting `borged` is when it started, and it lasts 300 + 60 * (2 *
# numborged) seconds: longer each time. The chatterbox's countdown uses the same formula. A numborged that's
# unset, or not a number (a setting of 0 is stored as " "), counts as 1, and a `borged` of 1, from before it was a
# time, reads as long over. Takes their settings if the caller has read them.
sub is_borged
{
  my ($self, $settings) = @_;
  $settings ||= $self->VARS;
  return 0 unless $settings->{borged};
  my ($count) = ($settings->{numborged} // '') =~ /^\s*(-?\d+)\s*$/;
  $count ||= 1;
  return (time - $settings->{borged} < 300 + 60 * 2 * $count) ? 1 : 0;
}

sub borg
{
  my ($self) = @_;
  my $settings = $self->VARS;
  $settings->{numborged} = ($settings->{numborged} || 0) + 1;
  $settings->{borged} = time;
  return $self->set_vars($settings);
}

# Let them out. These two only change the settings they're given, and the caller saves them.
sub unborg
{
  my ($self, $settings) = @_;
  $settings->{lastborg} = $settings->{borged} if $settings->{borged};
  delete $settings->{borged};
  $self->DB->sqlUpdate('room', { borgd => '0' }, 'member_user=' . int($self->node_id));
  return 1;
}

# The same if their time is up. True if it was.
sub end_borg_if_over
{
  my ($self, $settings) = @_;
  return 0 if $self->is_guest || !$settings->{borged} || $self->is_borged($settings);
  return $self->unborg($settings);
}

# Give somebody 10 GP of theirs and a point of sanctity. It takes level 11, or an editor; neither of them may have
# opted out of GP, and only admins may sanctify themselves. Cool Man Eddie tells them, and it's logged. For the
# Sanctify page and the chatterbox's /sanctify: anonymous leaves the giver out of the message, and in_catbox says
# that it happened in the chatterbox. Returns { success => 1, amount, recipient } or { success => 0, error }.
sub SANCTIFY_LEVEL { return 11 }
sub SANCTIFY_GP    { return 10 }

sub sanctify
{
  my ($self, $member, %how) = @_;
  my ($level, $gp) = ($self->SANCTIFY_LEVEL, $self->SANCTIFY_GP);
  my $refuse = sub { return { success => 0, error => $_[0] } };

  my $giver = $self->_account_now;
  return $refuse->('You must be logged in.') if !$giver || $giver->is_guest;
  return $refuse->('You have opted out of the GP system.') if $giver->gp_optout;
  return $refuse->("You must be at least Level $level to sanctify users.") if $giver->level < $level && !$giver->is_editor;
  return $refuse->("You need at least $gp GP to sanctify a user.") if ($giver->GP || 0) < $gp;

  $member = $member->_account_now;
  return $refuse->('User not found.') if !$member || $member->is_guest;
  return $refuse->('You cannot sanctify yourself.') if $member->node_id == $giver->node_id && !$giver->is_admin;
  return $refuse->($member->title . ' has opted out of the GP system.') if $member->gp_optout;

  $member->add_sanctity(1);
  $member->add_gp($gp);
  $giver->add_gp(-$gp);

  my $where = $how{in_catbox} ? ' in the chatterbox.' : '.';
  Everything::SecurityLog->record(SECLOG_SANCTIFY, $giver,
    $giver->title . ' sanctified ' . $member->title . " with $gp GP$where", $member);

  if (my $eddie = $self->APP->node_by_name('Cool Man Eddie', 'user')) {
    $eddie->send_message($member, q{Whoa! You've been [Sanctify|sanctified]}
      . ($how{in_catbox} ? ' in the catbox' : '') . ($how{anonymous} ? '' : ' by [' . $giver->title . ']') . '!');
  }
  return { success => 1, amount => $gp, recipient => $member };
}

# Is $cleartext, as typed to sign in, its password? How one is stored is in Everything::Password.
sub password_matches
{
  my ($self, $cleartext) = @_;
  return Everything::Password::matches($self->NODEDATA, $cleartext);
}

# Does a sign-in cookie ("title|<passwd column>") belong to it? $cookie_pass is the second part.
sub password_cookie_matches
{
  my ($self, $cookie_pass) = @_;
  return 0 if Everything::Password::form($self->NODEDATA) eq 'none';
  return defined $cookie_pass && length $cookie_pass && $cookie_pass eq $self->passwd ? 1 : 0;
}

# On this copy only, for a caller that goes on to save the whole user
sub set_password
{
  my ($self, $cleartext) = @_;
  @{$self->NODEDATA}{qw(passwd salt)} = Everything::Password::create($cleartext);
  return 1;
}

# Give it a new password, now
sub change_password
{
  my ($self, $cleartext) = @_;
  return $self->_store_password(Everything::Password::create($cleartext));
}

# They've just signed in with $cleartext: if it's stored in an older form, store it properly
sub modernize_password
{
  my ($self, $cleartext) = @_;
  return Everything::Password::is_old_form($self->NODEDATA) ? $self->change_password($cleartext) : 0;
}

# Just these two columns. updateNode rewrites every column from the cached copy, so a stale cached value (lasttime,
# say, which is a memorial for some accounts) would overwrite the database -- or, under a strict sql_mode, fail the
# write and with it the sign-in or reset.
sub _store_password
{
  my ($self, $passwd, $salt) = @_;
  @{$self->NODEDATA}{qw(passwd salt)} = ($passwd, $salt);
  return 0 unless $self->DB->sqlUpdate('user', { passwd => $passwd, salt => $salt }, 'user_id=' . int($self->node_id));
  $self->DB->getCache->bumpVersionAndRecache($self->NODEDATA);
  return 1;
}

# The parameters of an emailed link that sets its password to $cleartext, until $expiry: to 'activate' a new account
# or 'reset' the password of one. A link is made from the salt, so an account without one gets it first.
sub password_link
{
  my ($self, $cleartext, $action, $expiry) = @_;

  $self->_store_password(Everything::Password::NO_PASSWORD(), Everything::Password::new_salt()) unless length($self->salt // '');

  return {
    user   => $self->title,
    token  => Everything::Password::link_token($self->NODEDATA->{salt}, $cleartext, $action, $expiry),
    action => $action,
    expiry => $expiry,
  };
}

# Somebody followed that link and typed $cleartext: whether the link is good
sub good_password_link
{
  my ($self, $action, $expiry, $cleartext, $token) = @_;
  $_ //= '' foreach ($action, $expiry, $cleartext, $token);
  my $salt = $self->NODEDATA->{salt} // '';

  # Every link carries its expiry, a ten-digit time, and is made from the account's salt.
  return 0 if $expiry !~ /\A[0-9]{10}\z/ || time() > $expiry;
  return 0 if !length($salt) || ref($cleartext) || ref($token);
  return 0 if $action ne 'activate' && $action ne 'reset';
  return 0 if Everything::Password::link_token($salt, $cleartext, $action, $expiry) ne $token;
  return 1;
}

# The same, and then that's the password
sub use_password_link
{
  my ($self, $action, $expiry, $cleartext, $token) = @_;
  return 0 unless $self->good_password_link($action, $expiry, $cleartext, $token);

  $self->change_password($cleartext);
  Everything::SecurityLog->record($action eq 'activate' ? SECLOG_USER_SIGNUP : SECLOG_PASSWORD_RESET,
    $self, $self->title . " account $action");
  return 1;
}

# What an account can hold: user.nick is varchar(20) and user.realname varchar(40). An address can be as long as SMTP
# delivers (RFC 5321), and user.email holds that (#4914).
sub max_name_length { return 20 }
sub max_realname_length { return 40 }
sub max_email_length { return 254 }

# The next six are class methods, for a name or an address somebody asks for. The sign up form
# (react/utils/usernameRules.js, emailRules.js) checks the same rules in the same order, and has its own words for them.
my %NAME_PROBLEMS = (
  empty            => 'Username is required',
  too_long         => 'Usernames can be at most 20 characters',
  bad_characters   => q{Usernames can't contain [ ] < > & { } | / or \\},
  no_letters       => 'Usernames need at least one letter or number',
  edge_space       => q{Usernames can't start or end with a space},
  double_space     => q{Usernames can't have two spaces in a row},
  mixed_separators => q{Usernames can't mix spaces and underscores},
);

# Which rule a new name breaks, as one of those codes, or '' if it's fine (#4693)
sub name_problem
{
  my ($class, $name) = @_;
  $name //= '';
  return 'empty' if $name eq '';
  return 'too_long' if length($name) > $class->max_name_length;
  return 'bad_characters' if $name =~ /[\[\]<>&{}|\/\\]/;
  return 'no_letters' if $name =~ /^\W+$/;
  return 'edge_space' if $name =~ /^\s|\s$/;
  return 'double_space' if $name =~ /\s\s/;
  return 'mixed_separators' if $name =~ / .*_|_.* /;
  return '';
}

sub name_problem_message
{
  my ($class, $problem) = @_;
  return $NAME_PROBLEMS{$problem // ''} // '';
}

# What has that name already, or nothing: an account, or a group or one of the site's own pages that an account
# could be taken for. Spaces and underscores are the same to it.
sub name_taken_by
{
  my ($class, $name) = @_;
  my @names = $name;
  push @names, $name =~ tr/_/ /r if $name =~ /_/;
  push @names, $name =~ tr/ /_/r if $name =~ / /;
  foreach my $try (@names)
  {
    foreach my $type (qw(user usergroup nodetype fullpage document superdoc superdocnolinks restricted_superdoc))
    {
      my $node = $class->APP->node_by_name($try, $type);
      return $node if $node;
    }
  }
  return;
}

# What's wrong with an address, as a message, or '' if it's fine
sub email_problem
{
  my ($class, $email) = @_;
  $email //= '';
  return 'Email addresses can be at most ' . $class->max_email_length . ' characters'
    if length($email) > $class->max_email_length;
  return 'Email does not appear to be valid' if $email !~ /.+@[\w\d.-]+\.[\w]+\z/;
  return '';
}

# The domain of an address that's in the "known spam domains" setting and not in "known good domains", or ''
sub spam_email_domain
{
  my ($class, $email) = @_;
  my $domain = lc($email // '');
  $domain =~ s/.*?@//g;
  return '' unless length $domain;
  my ($spam, $good) = map { Everything::Settings->named($_) } 'known spam domains', 'known good domains';
  return (exists $spam->{$domain} && !exists $good->{$domain}) ? $domain : '';
}

# The locked account that has an address, if one does
sub locked_with_email
{
  my ($class, $email) = @_;
  my ($id) = $class->DB->{dbh}->selectrow_array(q{SELECT user_id FROM user WHERE email=? AND acctlock != ''}, {}, $email);
  return $id ? $class->APP->node_by_id($id) : undef;
}

# How long a new account's first link works
sub days_to_activate { return 10 }

# Make a new account (a class method), which can't sign in until its emailed link is followed. Returns it, or
# nothing if the name can't be one.
sub sign_up
{
  my ($class, $name, $password, $email) = @_;
  my ($APP, $DB) = ($class->APP, $class->DB);
  return if !defined($name) || $name eq '' || length($name) > $class->max_name_length;

  # In place of a password, the first link's token and when it expires, in case it has to be sent again
  my $salt = Everything::Password::new_salt();
  my $expiry = time() + $class->days_to_activate * 86400;
  my $token = Everything::Password::link_token($salt, $password, 'activate', $expiry);
  my $id = $DB->insertNode($name, 'user', -1, { nick => $name, email => $email, salt => $salt, passwd => "$token|$expiry" });
  my $self = $id ? $APP->node_by_id($id) : undef;
  return unless $self;

  my $address = Everything::ClientAddress->current;
  my $settings = $self->VARS;
  $settings->{showmessages_replylink} = 1;
  $settings->{ipaddy} = $address;
  $settings->{preference_last_update_time} = 1;
  $settings->{coolsafety} = 1;
  $self->set_vars($settings);
  $self->NODEDATA->{author_user} = $self->node_id;
  $DB->updateNode($self->NODEDATA, -1);

  $DB->sqlInsert('iplog', { iplog_user => $self->node_id, iplog_ipaddy => $address }) if $address;
  return $self;
}

# How sure reCAPTCHA was that a person signed up
sub remember_recaptcha_score
{
  my ($self, $score) = @_;
  my $settings = $self->VARS;
  $settings->{recaptcha_score} = $score;
  $self->set_vars($settings);
  return $self->DB->updateNode($self->NODEDATA, -1);
}

sub delete
{
  my ($self, $user) = @_;

  my ($id, $title) = ($self->node_id, $self->title);
  my $deleted = $self->SUPER::delete($user);
  return $deleted unless $deleted;

  Everything::SecurityLog->record(SECLOG_USER_DELETION, $user, "Deleted user $title (node_id $id)");
  # Other Users breaks on a room row whose member is gone
  $self->DB->sqlDelete('room', "member_user=$id");
  return $deleted;
}

1;
