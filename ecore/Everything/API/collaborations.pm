use Object::Pad;

class Everything::API::collaborations :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;

## no critic (ProhibitBuiltinHomonyms)

# API for managing collaborations
# Collaborations are private group documents with access control and edit locking

sub routes {
    return {
        'POST /:id/action/save'         => 'save',
        'POST /:id/action/lock'         => 'lock',
        'POST /:id/action/unlock'       => 'unlock',
        'POST /:id/action/addmember'    => 'addmember',
        'POST /:id/action/removemember' => 'removemember',
        'POST /:id/action/delete'       => 'delete',
    };
}

sub save {
    my ($self, $REQUEST, $id) = @_;

    # Must be logged in
    if ($REQUEST->is_guest) {
        return [$self->HTTP_UNAUTHORIZED, {success => 0, error => 'Must be logged in'}];
    }

    my $user = $REQUEST->user;
    my $DB = $self->DB;

    # Get the collaboration node
    my $node = $self->APP->node_by_id($id);

    unless ($node && $node->type->title eq 'collaboration') {
        return [$self->HTTP_OK, {success => 0, error => 'Collaboration not found'}];
    }

    # Check access
    unless ($node->can_access($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'Permission denied'}];
    }

    # Not while someone else is editing it
    unless ($node->can_edit_now($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'Document is locked by another user'}];
    }

    # Get POST data
    my $data = $REQUEST->JSON_POSTDATA;

    unless ($data && ref($data) eq 'HASH') {
        return [$self->HTTP_OK, {success => 0, error => 'Invalid request data'}];
    }

    # Update doctext if provided
    if (exists $data->{doctext}) {
        $node->NODEDATA->{doctext} = $data->{doctext} // '';
    }

    # Update public flag if provided
    if (exists $data->{public}) {
        $node->NODEDATA->{public} = $data->{public} ? 1 : 0;
    }

    # It's theirs for another while
    $node->set_lock($user);

    # Update the node. Access and the lock were checked above; members aren't the node's author,
    # so updateNode's own author-or-admin check would refuse them (#4631).
    unless ($DB->updateNode($node->NODEDATA, -1)) {
        return [$self->HTTP_OK, {success => 0, error => 'The collaboration could not be saved'}];
    }

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Collaboration saved'
    }];
}

# The edit form asks for this when it opens. The answer has the text as it is now, because nobody else can
# change it from here on.
sub lock {
    my ($self, $REQUEST, $id) = @_;

    my $user = $REQUEST->user;
    my $node = $self->APP->node_by_id($id);

    unless ($node && $node->type->title eq 'collaboration') {
        return [$self->HTTP_OK, {success => 0, error => 'Collaboration not found'}];
    }

    unless ($node->can_access($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'Permission denied'}];
    }

    unless ($node->can_edit_now($user)) {
        my $holder = $self->APP->node_by_id($node->locked_by);
        return [$self->HTTP_OK, {success => 0, error => 'Locked by ' . ($holder ? $holder->title : 'another user')}];
    }

    unless ($node->save_lock($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'The collaboration could not be locked'}];
    }

    return [$self->HTTP_OK, {
        success => 1,
        doctext => $node->NODEDATA->{doctext} // '',
        public  => $node->NODEDATA->{public} ? 1 : 0,
    }];
}

sub unlock {
    my ($self, $REQUEST, $id) = @_;

    # Must be logged in
    if ($REQUEST->is_guest) {
        return [$self->HTTP_UNAUTHORIZED, {success => 0, error => 'Must be logged in'}];
    }

    my $user = $REQUEST->user;
    my $DB = $self->DB;

    # Get the collaboration node
    my $node = $self->APP->node_by_id($id);

    unless ($node && $node->type->title eq 'collaboration') {
        return [$self->HTTP_OK, {success => 0, error => 'Collaboration not found'}];
    }

    # Check access
    unless ($node->can_access($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'Permission denied'}];
    }

    unless ($node->can_edit_now($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'Cannot unlock - document is locked by another user'}];
    }

    $node->save_lock(undef);

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Document unlocked'
    }];
}

sub addmember {
    my ($self, $REQUEST, $id) = @_;

    # Must be logged in
    if ($REQUEST->is_guest) {
        return [$self->HTTP_UNAUTHORIZED, {success => 0, error => 'Must be logged in'}];
    }

    my $user = $REQUEST->user;

    # Only admins and CEs can manage members
    unless ($user->is_admin || $user->is_editor) {
        return [$self->HTTP_OK, {success => 0, error => 'Only administrators and editors can manage members'}];
    }

    my $DB = $self->DB;

    # Get the collaboration node
    my $node = $self->APP->node_by_id($id);

    unless ($node && $node->type->title eq 'collaboration') {
        return [$self->HTTP_OK, {success => 0, error => 'Collaboration not found'}];
    }

    # Get POST data
    my $data = $REQUEST->JSON_POSTDATA;

    unless ($data && ref($data) eq 'HASH' && $data->{name}) {
        return [$self->HTTP_OK, {success => 0, error => 'Member name required'}];
    }

    my $name = $data->{name};

    # Look up the user or usergroup
    my $member = $DB->getNode($name, 'user') || $DB->getNode($name, 'usergroup');

    unless ($member) {
        return [$self->HTTP_OK, {success => 0, error => "User or group '$name' not found"}];
    }

    # Check if already a member
    my $group = $node->NODEDATA->{group} || [];
    if (grep { $_ == $member->{node_id} } @$group) {
        return [$self->HTTP_OK, {success => 0, error => "'$name' is already a member"}];
    }

    # Add to the group (signature: $NODE, $USER, $insert)
    $DB->insertIntoNodegroup($node->NODEDATA, -1, $member);

    # Refresh and return updated members
    $node->cache_refresh;

    return [$self->HTTP_OK, {
        success => 1,
        message => "Added '$name' to collaboration",
        members => $node->members
    }];
}

sub removemember {
    my ($self, $REQUEST, $id) = @_;

    # Must be logged in
    if ($REQUEST->is_guest) {
        return [$self->HTTP_UNAUTHORIZED, {success => 0, error => 'Must be logged in'}];
    }

    my $user = $REQUEST->user;

    # Only admins and CEs can manage members
    unless ($user->is_admin || $user->is_editor) {
        return [$self->HTTP_OK, {success => 0, error => 'Only administrators and editors can manage members'}];
    }

    my $DB = $self->DB;

    # Get the collaboration node
    my $node = $self->APP->node_by_id($id);

    unless ($node && $node->type->title eq 'collaboration') {
        return [$self->HTTP_OK, {success => 0, error => 'Collaboration not found'}];
    }

    # Get POST data
    my $data = $REQUEST->JSON_POSTDATA;

    unless ($data && ref($data) eq 'HASH' && $data->{node_id}) {
        return [$self->HTTP_OK, {success => 0, error => 'Member node_id required'}];
    }

    my $member_id = $data->{node_id};

    # Get the member node
    my $member = $DB->getNodeById($member_id);

    unless ($member) {
        return [$self->HTTP_OK, {success => 0, error => 'Member not found'}];
    }

    # Remove from the group
    $DB->removeFromNodegroup($node->NODEDATA, $member, -1);

    # Refresh and return updated members
    $node->cache_refresh;

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Member removed',
        members => $node->members
    }];
}

# Delete a collaboration. Reuses the same permission + delete path as the generic
# node API (Everything::API::nodes): the node's own can_delete_node (author/admin),
# not the broader collaboration edit access. Replaces the op=nuke dispatch
# (Collaboration.js / CollaborationEdit.js). #4335 Phase 2.
sub delete {
    my ($self, $REQUEST, $id) = @_;

    if ($REQUEST->is_guest) {
        return [$self->HTTP_UNAUTHORIZED, {success => 0, error => 'Must be logged in'}];
    }

    my $user = $REQUEST->user;
    my $node = $self->APP->node_by_id($id);

    unless ($node && $node->type->title eq 'collaboration') {
        return [$self->HTTP_OK, {success => 0, error => 'Collaboration not found'}];
    }

    unless ($node->can_delete_node($user)) {
        return [$self->HTTP_FORBIDDEN, {success => 0, error => 'Permission denied'}];
    }

    # Honor the legacy op=nuke guard
    if ($node->parameter('prevent_nuke')) {
        return [$self->HTTP_OK, {success => 0, error => 'This collaboration cannot be deleted'}];
    }

    my $node_id = $node->node_id;
    $node->delete($user);

    return [$self->HTTP_OK, {success => 1, deleted => $node_id, message => 'Collaboration deleted'}];
}

guard NoGuest => qw(save lock unlock addmember removemember delete);

1;
