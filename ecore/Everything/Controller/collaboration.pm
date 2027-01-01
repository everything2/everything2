use Object::Pad;

class Everything::Controller::collaboration :isa(Everything::Controller);

use namespace::autoclean;

# Collaborations are documents a group works on together. Who may read and edit one, and who is editing it
# now, is for the node to say (Everything::Node::collaboration). These pages only read: the edit form takes
# the lock itself, once it's on screen (POST /api/collaborations/:id/action/lock).

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user       = $REQUEST->user;
    my $can_access = $node->can_access($user);
    my $is_public  = $node->NODEDATA->{public} ? 1 : 0;
    my $locked_by  = $node->locked_by;

    # The text goes to people who can read the collaboration, the member list to those in it.
    my $can_read = $can_access || $is_public;

    return $self->render_react_page($REQUEST, $node, {
        type => 'collaboration',
        collaboration => {
            %{ $self->_about($node) },
            doctext => $can_read ? ($node->NODEDATA->{doctext} || '') : '',
            author => $self->_reference($node->author_user),
            createtime => $node->NODEDATA->{createtime},
        },
        members => $can_access ? $node->members : [],
        lockedby => $self->_reference($locked_by),
        can_access => $can_access,
        can_edit => $node->can_edit_now($user),
        is_locked => $locked_by ? 1 : 0,
        is_locked_by_me => $locked_by == $user->node_id ? 1 : 0,
        is_public => $is_public,
    });
}

# The edit form, or the page for someone who can't edit it now
sub useredit {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    return $self->display($REQUEST, $node) unless $node->can_edit_now($user);

    return $self->render_react_page($REQUEST, $node, {
        type => 'collaborationEdit',
        collaboration => $self->_about($node),
        members => $node->members,
        can_manage_members => $user->is_editor ? 1 : 0,
    });
}

sub _about {
    my ($self, $node) = @_;
    return { node_id => int($node->node_id), title => $node->title, public => $node->NODEDATA->{public} ? 1 : 0 };
}

sub _reference {
    my ($self, $id) = @_;
    my $node = $id ? $self->APP->node_by_id($id) : undef;
    return $node ? { node_id => int($id), title => $node->title } : undef;
}

1;
