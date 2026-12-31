use Object::Pad;

class Everything::API::usergroups :isa(Everything::API::nodes);

use namespace::autoclean;
use Everything::Achievements;
use Everything::Guard;
use Everything::SecurityLog qw(SECLOG_USERGROUP_MEMBERS);
use Everything::Settings;

sub CREATE_ALLOWED { return 1 }

sub routes {
  my ($self) = @_;

  my $routes = $self->SUPER::routes;
  $routes->{':id/action/adduser'} = 'adduser(:id)';
  $routes->{':id/action/removeuser'} = 'removeuser(:id)';
  $routes->{':id/action/leave'} = 'leave(:id)';
  $routes->{':id/action/reorder'} = 'reorder(:id)';
  $routes->{':id/action/description'} = 'update_description(:id)';
  $routes->{':id/action/transfer_ownership'} = 'transfer_ownership(:id)';
  $routes->{':id/action/weblogify'} = 'weblogify(:id)';
  $routes->{':id/writeups'} = 'nodelet_writeups(:id)';

  return $routes;
}

# Returns the Usergroup Writeups nodelet payload for a given group, so the
# nodelet can repaint in place after the user picks a different group (the
# nodeletusergroup preference is persisted separately via /api/preferences/set).
# Replaces the full-page reload the retired changeusergroup opcode forced (#4312).
sub nodelet_writeups
{
  my ($self, $REQUEST, $id) = @_;

  my $user = $REQUEST->user;
  if ($user->is_guest) {
    return [$self->HTTP_UNAUTHORIZED, { success => 0, error => 'Must be logged in' }];
  }

  my $group = $self->APP->node_by_id($id);
  unless ($group && $group->type->title eq 'usergroup') {
    return [$self->HTTP_NOT_FOUND, { success => 0, error => 'Usergroup not found' }];
  }

  my $data = $user->usergroup_writeups($group);
  unless ($data) {
    return [$self->HTTP_NOT_FOUND, { success => 0, error => 'Usergroup not found' }];
  }

  return [$self->HTTP_OK, { success => 1, usergroupData => $data }];
}

# Build enhanced member data with flags, is_owner, is_current
# This mirrors what the controller does for initial page render
sub _build_enhanced_group
{
  my ($self, $group, $user) = @_;

  my $owner_id = $group->owner_id;
  my $user_id = $user->node_id;
  my $group_title = $group->title;

  # Flags to show based on usergroup context
  my $show_admin_flag = ($group_title ne 'gods');
  my $show_ce_flag = ($group_title ne 'Content Editors');

  my @enhanced_members;

  # Refresh the group to get current members
  my $members = $group->NODEDATA->{group} || [];

  foreach my $member_id (@$members) {
    my $member = $self->APP->node_by_id($member_id);
    next unless $member;
    my $is_user = $member->isa('Everything::Node::user'); # or another usergroup

    my $member_ref = $member->json_reference;

    # Build flags string
    my $flags = '';
    if ($is_user && $show_admin_flag) {
      if ($member->is_admin
          && !$member->parameter('hide_chatterbox_staff_symbol')) {
        $flags .= '@';
      }
    }

    if ($is_user && $show_ce_flag) {
      if ($member->in_group('Content Editors')
          && !$member->is_admin
          && !$member->parameter('hide_chatterbox_staff_symbol')) {
        $flags .= '$';
      }
    }

    if ($is_user && $show_admin_flag && $member->in_group('chanops')) {
      $flags .= '+';
    }

    # Mark owner and current user
    my $is_owner = ($member_id == $owner_id) ? 1 : 0;
    my $is_current = ($member_id == $user_id) ? 1 : 0;

    push @enhanced_members, {
      %$member_ref,
      flags => $flags,
      is_owner => $is_owner,
      is_current => $is_current
    };
  }

  return \@enhanced_members;
}

# Check if user can manage the usergroup (admin, editor, or owner)
sub _can_manage_usergroup
{
  my ($self, $REQUEST, $id) = @_;

  my $user = $REQUEST->user;

  # Guests cannot manage
  if ($user->is_guest) {
    return [0, $self->HTTP_FORBIDDEN];
  }

  # Get the usergroup
  my $group = $self->APP->node_by_id($id);
  unless ($group && $group->type->title eq 'usergroup') {
    return [0, $self->HTTP_NOT_FOUND];
  }

  # Admins can always manage
  if ($user->is_admin) {
    return [1, $group, $user];
  }

  # Staff groups are managed by admins only, whoever the editor or owner is.
  if ($group->is_staff) {
    return [0, $self->HTTP_FORBIDDEN];
  }

  # Editors can manage
  if ($user->is_editor) {
    return [1, $group, $user];
  }

  # Usergroup owners can manage their own group
  if ($group->is_owned_by($user)) {
    return [1, $group, $user];
  }

  return [0, $self->HTTP_FORBIDDEN];
}

sub _group_operation_permissions
{
  my ($orig, $self, $REQUEST, $id) = @_;

  my $output = $self->_can_manage_usergroup($REQUEST, $id);
  unless ($output->[0]) {
    return [$output->[1]];
  }
  my ($node, $user) = ($output->[1], $output->[2]);

  my $data = $REQUEST->JSON_POSTDATA('list');

  unless(ref $data eq 'ARRAY')
  {
    return [$self->HTTP_OK, { success => 0, error => 'Expected a list of node ids' }];
  }

  # Node ids only: whole positive numbers.
  foreach my $item_id (@{$data}) {
    unless (defined($item_id) && !ref($item_id) && $item_id =~ /^\d+$/ && $item_id > 0) {
      return [$self->HTTP_OK, { success => 0, error => 'Expected a list of node ids' }];
    }
  }
  $data = [ map { int($_) } @{$data} ];

  return $self->$orig($user, $node, $data);
}

# Who added or removed whom goes in the security log, an entry for each. Leaving by yourself doesn't.
sub _log_members
{
  my ($self, $user, $group, $what, @members) = @_;
  Everything::SecurityLog->record(SECLOG_USERGROUP_MEMBERS, $user, "$what [" . $group->title . "[usergroup]]", $_) for @members;
  return;
}

sub adduser
{
  my ($self, $user, $group, $data) = @_;

  # Get current group members to avoid duplicates
  my %current_members = map { $_ => 1 } @{$group->NODEDATA->{group} || []};

  my @to_add;
  foreach my $item_id (@{$data}) {
    next if $current_members{$item_id}++;

    # Verify the item exists and is a user or usergroup
    my $item = $self->APP->node_by_id($item_id);
    next unless $item;
    my $item_type = $item->type->title;
    next unless $item_type eq 'user' || $item_type eq 'usergroup';
    push @to_add, $item->NODEDATA;
  }

  # -1: the caller's permission was checked above (canUpdateNode only allows the author)
  $self->DB->insertIntoNodegroup($group->NODEDATA, -1, \@to_add) if @to_add;

  # Refresh and return updated group with enhanced member data
  $group->cache_refresh;
  my %is_in = map { $_ => 1 } @{$group->NODEDATA->{group} || []};
  $self->_log_members($user, $group, 'added to', grep { $is_in{$_} } map { $_->{node_id} } @to_add);

  # Some groups carry an achievement (the check skips anything that isn't a user)
  Everything::Achievements->check($_->{node_id}, 'usergroup') for @to_add;

  return [$self->HTTP_OK, { group => $self->_build_enhanced_group($group, $user) }];
}

sub removeuser
{
  my ($self, $user, $group, $data) = @_;

  # Check if owner is trying to remove themselves
  my $owner_id = $group->owner_id;

  # Prevent owner from removing themselves - they must transfer ownership first.
  # Checked before anything is removed, so the request is all-or-nothing.
  if ($owner_id && grep { $_ == $owner_id } @{$data}) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Cannot remove the group owner. Transfer ownership first.'
    }];
  }

  my %was_in = map { $_ => 1 } @{$group->NODEDATA->{group} || []};
  my @removed;
  foreach my $item_id (grep { $_ } map { $self->as_id($_) } @{$data}) {
    push @removed, $item_id if delete $was_in{$item_id};
    $self->DB->removeFromNodegroup($group->NODEDATA, $item_id, -1);
  }

  # Refresh and return updated group with enhanced member data
  $group->cache_refresh;
  $self->_log_members($user, $group, 'removed from', @removed);

  return [$self->HTTP_OK, { group => $self->_build_enhanced_group($group, $user) }];
}

# Allow a user to leave a usergroup they're a member of
# Unlike removeuser, this doesn't require admin permissions - just membership
sub _leave_permissions
{
  my ($orig, $self, $REQUEST, $id) = @_;

  # Must be logged in
  if ($REQUEST->user->is_guest) {
    return [$self->HTTP_FORBIDDEN, { success => 0, error => 'Must be logged in to leave a group' }];
  }

  # Get the usergroup - force fresh fetch to avoid race condition with recent adds
  my $group_hash = $self->DB->getNodeById($id, 'force');
  unless ($group_hash && $group_hash->{type}{title} eq 'usergroup') {
    return [$self->HTTP_NOT_FOUND, { success => 0, error => 'Usergroup not found' }];
  }

  # Check if user is actually in the group using direct DB query for accuracy
  my $user = $REQUEST->user;
  my $user_id = $user->node_id;
  my $in_group = $self->DB->sqlSelect('node_id', 'nodegroup',
    "nodegroup_id=$id AND node_id=$user_id");

  unless ($in_group) {
    return [$self->HTTP_BAD_REQUEST, { success => 0, error => 'You are not a member of this group' }];
  }

  # Get the blessed node object for the leave operation
  my $group = $self->APP->node_by_id($id);
  return $self->$orig($REQUEST, $group, $user);
}

sub leave
{
  my ($self, $REQUEST, $group, $user) = @_;

  if ($group->is_owned_by($user)) {
    return [$self->HTTP_OK, { success => 0, error => 'You own this group. Transfer ownership first.' }];
  }

  # Remove the user from the group
  $self->DB->removeFromNodegroup($group->NODEDATA, $user->NODEDATA, -1);

  return [$self->HTTP_OK, {
    success => 1,
    message => 'You have left ' . $group->title
  }];
}

# Reorder requires array of node_ids in new order
sub _reorder_permissions
{
  my ($orig, $self, $REQUEST, $id) = @_;

  my $output = $self->_can_manage_usergroup($REQUEST, $id);
  unless ($output->[0]) {
    return [$output->[1]];
  }
  my ($node, $user) = ($output->[1], $output->[2]);

  my $data = $REQUEST->JSON_POSTDATA('list');

  unless(ref $data eq 'ARRAY')
  {
    return [$self->HTTP_OK, { success => 0, error => 'Expected array of node IDs' }];
  }

  return $self->$orig($user, $node, $data);
}

sub reorder
{
  my ($self, $user, $group, $new_order) = @_;

  # Every member once: a list from before someone joined or left would undo that
  my %current_members = map { $_ => 1 } @{ $self->DB->{dbh}->selectcol_arrayref(
    'SELECT node_id FROM nodegroup WHERE nodegroup_id = ?', {}, $group->node_id) };
  foreach my $id (@{$new_order}) {
    unless ($self->as_id($id) && $current_members{$id}) {
      return [$self->HTTP_OK, { success => 0, error => "Node $id is not in this group" }];
    }
  }
  my %listed = map { $_ => 1 } @{$new_order};
  if (keys %listed != keys %current_members || @{$new_order} != keys %listed) {
    return [$self->HTTP_OK, { success => 0, error => 'The members have changed since you opened this list. Reload the page and try again.' }];
  }

  $self->DB->replaceNodegroup($group->NODEDATA, $new_order, -1);

  # Refresh and return updated group with enhanced member data
  $group->cache_refresh;

  return [$self->HTTP_OK, {
    success => 1,
    group => $self->_build_enhanced_group($group, $user)
  }];
}

# Update description - permission wrapper
sub _description_permissions
{
  my ($orig, $self, $REQUEST, $id) = @_;

  my $output = $self->_can_manage_usergroup($REQUEST, $id);
  unless ($output->[0]) {
    return [$output->[1], { success => 0, error => 'Permission denied' }];
  }
  my ($node, $user) = ($output->[1], $output->[2]);

  my $data = $REQUEST->JSON_POSTDATA;
  unless (ref $data eq 'HASH' && exists $data->{doctext}) {
    return [$self->HTTP_OK, { success => 0, error => 'Missing doctext parameter' }];
  }

  return $self->$orig($user, $node, $data->{doctext});
}

sub update_description
{
  my ($self, $user, $group, $doctext) = @_;

  $group->NODEDATA->{doctext} = $doctext;
  $self->DB->updateNode($group->NODEDATA, -1);

  # Refresh the node cache
  $group->cache_refresh;

  return [$self->HTTP_OK, {
    success => 1,
    doctext => $doctext
  }];
}

# Transfer ownership - permission wrapper (only owner can transfer)
sub _transfer_ownership_permissions
{
  my ($orig, $self, $REQUEST, $id) = @_;

  my $user = $REQUEST->user;

  # Must be logged in
  if ($user->is_guest) {
    return [$self->HTTP_FORBIDDEN, { success => 0, error => 'Must be logged in' }];
  }

  # Get the usergroup
  my $group = $self->APP->node_by_id($id);
  unless ($group && $group->type->title eq 'usergroup') {
    return [$self->HTTP_NOT_FOUND, { success => 0, error => 'Usergroup not found' }];
  }

  # Only current owner (or admin) can transfer ownership
  my $is_owner = $group->is_owned_by($user);

  unless ($is_owner || $user->is_admin) {
    return [$self->HTTP_FORBIDDEN, { success => 0, error => 'Only the owner can transfer ownership' }];
  }

  my $data = $REQUEST->JSON_POSTDATA;
  unless (ref $data eq 'HASH' && $data->{new_owner_id}) {
    return [$self->HTTP_OK, { success => 0, error => 'Missing new_owner_id parameter' }];
  }

  return $self->$orig($user, $group, $data->{new_owner_id});
}

sub transfer_ownership
{
  my ($self, $user, $group, $new_owner_id) = @_;

  # Verify the new owner is a member of the group
  my %current_members = map { $_ => 1 } @{$group->NODEDATA->{group} || []};
  unless ($current_members{$new_owner_id}) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'New owner must be a member of the group'
    }];
  }

  # Verify new owner is a user (not a usergroup)
  my $new_owner = $self->APP->node_by_id($new_owner_id);
  unless ($new_owner && $new_owner->type->title eq 'user') {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'New owner must be a user'
    }];
  }

  $group->set_parameter('usergroup_owner', $new_owner_id);

  # Increment cache version so changes are visible
  $self->DB->{cache}->incrementGlobalVersion($group->NODEDATA);

  # Refresh and return updated group with enhanced member data
  $group->cache_refresh;

  return [$self->HTTP_OK, {
    success => 1,
    message => 'Ownership transferred to ' . $new_owner->title,
    group => $self->_build_enhanced_group($group, $user)
  }];
}

# Weblogify - admin-only permission wrapper
sub _weblogify_permissions
{
  my ($orig, $self, $REQUEST, $id) = @_;

  my $user = $REQUEST->user;

  # Must be admin
  unless ($user->is_admin) {
    return [$self->HTTP_FORBIDDEN, { success => 0, error => 'Only admins can modify weblog settings' }];
  }

  # Get the usergroup
  my $group = $self->APP->node_by_id($id);
  unless ($group && $group->type->title eq 'usergroup') {
    return [$self->HTTP_NOT_FOUND, { success => 0, error => 'Usergroup not found' }];
  }

  # Handle DELETE request - remove weblogify setting
  if ($REQUEST->request_method eq 'DELETE') {
    return $self->remove_weblogify($user, $group);
  }

  # POST request - set/update weblogify
  my $data = $REQUEST->JSON_POSTDATA;
  unless (ref $data eq 'HASH' && defined $data->{ify_display}) {
    return [$self->HTTP_OK, { success => 0, error => 'Missing ify_display parameter' }];
  }

  return $self->$orig($user, $group, $data->{ify_display});
}

sub weblogify
{
  my ($self, $user, $group, $ify_display) = @_;

  my $group_id = $group->node_id;

  # Get the webloggables setting node
  my $wl = $self->DB->getNode('webloggables', 'setting');
  unless ($wl) {
    return [$self->HTTP_OK, { success => 0, error => 'Webloggables setting not found' }];
  }

  # Get current settings and update
  my $wSettings = Everything::Settings->of($wl);
  $wSettings->{$group_id} = $ify_display;
  Everything::Settings->save($wl, $wSettings);

  # Update each member of the usergroup to add this group to their can_weblog
  my $members = $group->NODEDATA->{group} || [];
  foreach my $member_id (@$members) {
    my $member = $self->DB->getNodeById($member_id);
    next unless $member;

    my $member_vars = Everything::Settings->of($member);
    next unless $member_vars;

    # Skip if already has this group in can_weblog
    my $can_weblog = $member_vars->{can_weblog} || '';
    next if $can_weblog =~ /\b$group_id\b/;

    # Add group to can_weblog
    if (length($can_weblog) == 0) {
      $member_vars->{can_weblog} = $group_id;
    } else {
      $member_vars->{can_weblog} = $can_weblog . ',' . $group_id;
    }

    Everything::Settings->save($member, $member_vars);
  }

  return [$self->HTTP_OK, {
    success => 1,
    message => "Weblog display set to '$ify_display' for " . $group->title,
    ify_display => $ify_display
  }];
}

sub remove_weblogify
{
  my ($self, $user, $group) = @_;

  my $group_id = $group->node_id;

  # Get the webloggables setting node
  my $wl = $self->DB->getNode('webloggables', 'setting');
  unless ($wl) {
    return [$self->HTTP_OK, { success => 0, error => 'Webloggables setting not found' }];
  }

  # Remove this group from webloggables
  my $wSettings = Everything::Settings->of($wl);
  delete $wSettings->{$group_id};
  Everything::Settings->save($wl, $wSettings);

  # Remove this group from each member's can_weblog
  my $members = $group->NODEDATA->{group} || [];
  foreach my $member_id (@$members) {
    my $member = $self->DB->getNodeById($member_id);
    next unless $member;

    my $member_vars = Everything::Settings->of($member);
    next unless $member_vars;

    my $can_weblog = $member_vars->{can_weblog} || '';
    next unless $can_weblog;

    # Remove this group_id from the can_weblog list
    my @groups = split(/,/, $can_weblog);
    @groups = grep { $_ != $group_id } @groups;
    $member_vars->{can_weblog} = join(',', @groups);

    Everything::Settings->save($member, $member_vars);
  }

  return [$self->HTTP_OK, {
    success => 1,
    message => "Weblog ify setting removed from " . $group->title
  }];
}

guard \&_group_operation_permissions => qw(adduser removeuser);
guard \&_reorder_permissions => qw(reorder);
guard \&_leave_permissions => qw(leave);
guard \&_description_permissions => qw(update_description);
guard \&_transfer_ownership_permissions => qw(transfer_ownership);
guard \&_weblogify_permissions => qw(weblogify);

1;

