package Everything::Page::message_inbox;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

sub buildReactData
{
  my ($self, $REQUEST) = @_;

  my $APP = $self->APP;
  my $DB = $self->DB;
  my $user = $REQUEST->user;

  my $is_admin = $user->is_admin;
  my $is_editor = $user->is_editor;

  # Get bot inboxes configuration - maps bot username to required usergroup
  # Only editors and above can access bot inboxes
  my @accessible_bots = ();
  if ($is_admin || $is_editor) {
    my $bot_inboxes_setting = $DB->getNode('bot inboxes', 'setting');
    my $bot_config = $bot_inboxes_setting ? Everything::getVars($bot_inboxes_setting) : {};

    # Build list of bots user can access
    foreach my $bot_name (sort { lc($a) cmp lc($b) } keys %$bot_config) {
      my $required_group = $bot_config->{$bot_name};
      my $group_node = $DB->getNode($required_group, 'usergroup');

      # Admin can access all bots, editors need to be in the required group
      if ($is_admin || ($group_node && $DB->isApproved($user->NODEDATA, $group_node))) {
        my $bot_user = $DB->getNode($bot_name, 'user');
        if ($bot_user) {
          push @accessible_bots, {
            node_id => $bot_user->{node_id},
            title => $bot_user->{title},
            requiredGroup => $required_group
          };
        }
      }
    }
  }

  # Build the set of usergroups this user can reasonably filter their
  # inbox by. Union of:
  #   (a) groups they have a usergroup-addressed message FROM in their inbox
  #       (covers "used to be a member but got messages then"), and
  #   (b) groups they are currently a member of (covers groups they could
  #       reasonably receive new mail in even if they haven't yet).
  # Admins/editors naturally inherit (b) by virtue of belonging to the
  # privileged usergroups. We deliberately do NOT enumerate every usergroup
  # on the site for non-members; the filter only wants suggestions the
  # user could plausibly want to act on.
  my $usergroup_type = $DB->getType('usergroup');
  my $accessible_usergroups = [];
  if ($usergroup_type) {
    my %seen;
    my $user_id = $user->node_id;
    my $type_id = $usergroup_type->{node_id};

    # (a) groups the user has received messages from
    my $msg_csr = $DB->sqlSelectMany(
      'DISTINCT node.node_id, node.title',
      "message JOIN node ON for_usergroup = node.node_id AND node.type_nodetype=$type_id",
      "for_user=$user_id AND for_usergroup != 0"
    );
    while (my $row = $msg_csr->fetchrow_hashref) {
      next if $seen{$row->{node_id}}++;
      push @$accessible_usergroups, {
        node_id => int($row->{node_id}),
        title   => $row->{title},
      };
    }

    # (b) groups the user is currently a member of
    my $mem_csr = $DB->sqlSelectMany(
      'DISTINCT node.node_id, node.title',
      "nodegroup JOIN node ON nodegroup.nodegroup_id = node.node_id "
        . "AND node.type_nodetype=$type_id",
      "nodegroup.node_id=$user_id"
    );
    while (my $row = $mem_csr->fetchrow_hashref) {
      next if $seen{$row->{node_id}}++;
      push @$accessible_usergroups, {
        node_id => int($row->{node_id}),
        title   => $row->{title},
      };
    }

    @$accessible_usergroups
      = sort { lc( $a->{title} ) cmp lc( $b->{title} ) } @$accessible_usergroups;
  }

  # The first page of the viewer's own messages. For a bot's inbox (?spy_user=) or one sender's
  # messages (?fromuser=), React reads the URL and asks the messages API, which checks access itself.
  my $inbox_messages = $APP->get_messages($user->NODEDATA, 25, 0, 0);
  my $inbox_count = $APP->get_message_count($user->NODEDATA, 'inbox', 0);
  my $inbox_archived_count = $APP->get_message_count($user->NODEDATA, 'inbox', 1);

  my $outbox_messages = $APP->get_sent_messages($user->NODEDATA, 25, 0, 0);
  my $outbox_count = $APP->get_message_count($user->NODEDATA, 'outbox', 0);
  my $outbox_archived_count = $APP->get_message_count($user->NODEDATA, 'outbox', 1);

  return {
    type => 'message_inbox',
    defaultTab => 'inbox',  # Default to inbox tab
    inbox => {
      messages => $inbox_messages,
      count => $inbox_count,
      archivedCount => $inbox_archived_count
    },
    outbox => {
      messages => $outbox_messages,
      count => $outbox_count,
      archivedCount => $outbox_archived_count
    },
    pageSize => 25,
    accessibleBots => \@accessible_bots,
    # Preserve the legacy key for any unmigrated callers; React now reads
    # accessibleUsergroups (broader: includes current-membership as well).
    usergroupsWithMessages => $accessible_usergroups,
    accessibleUsergroups   => $accessible_usergroups,
    currentUser => {
      node_id => $user->node_id,
      title => $user->title
    },
  };
}

__PACKAGE__->meta->make_immutable;
1;
