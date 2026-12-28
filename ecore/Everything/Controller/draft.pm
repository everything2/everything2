use Object::Pad;

class Everything::Controller::draft :isa(Everything::Controller);

use namespace::autoclean;

# Controller for draft nodes
# Builds React data for draft display, similar to writeup controller.
# Replaces legacy htmlpage draft_display_page with React-based rendering.
# Edit is inline on display page; basicedit available for admins.

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $APP = $self->APP;

    # Whoever can't see it was turned away before this (the page and /api/pagestate show search results)
    return $self->refuse($REQUEST)
        unless $node->can_read_node($user);

    # Build draft data similar to writeup display
    my $draft_data = $self->_build_draft_data($node, $user);

    # Build user permissions data
    my $user_data = {
        node_id   => $user->node_id,
        title     => $user->title,
        is_guest  => $user->is_guest  ? 1 : 0,
        is_editor => $user->is_editor ? 1 : 0,
        is_admin  => $user->is_admin  ? 1 : 0,
    };

    # Build contentData for React
    my $content_data = {
        type  => 'draft',
        draft => $draft_data,
        user  => $user_data
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

sub _build_draft_data {
    my ($self, $node, $user) = @_;

    my $DB = $self->DB;
    my $APP = $self->APP;
    my $nodedata = $node->NODEDATA;

    # Get author info
    my $author_node = $DB->getNodeById($node->author_user);
    my $author = $author_node ? {
        node_id => $author_node->{node_id},
        title   => $author_node->{title}
    } : undef;

    # Check if current user is the author
    my $is_author = !$user->is_guest && $node->author_user == $user->node_id;

    # Check edit permissions
    my $can_edit = $node->can_edit($user);

    # Get parent e2node if linked
    my $parent_id = $node->attached_to;
    my $parent = $parent_id ? $APP->node_by_id($parent_id) : undef;
    my $parent_e2node = $parent ? { node_id => $parent->node_id, title => $parent->title } : undef;

    # Get collaborators from NODEDATA (draft table field)
    my $collaborators = $nodedata->{collaborators} || '';

    # Build draft data structure
    return {
        node_id            => $node->node_id,
        title              => $node->title,
        doctext            => $node->doctext || '',
        author             => $author,
        is_author          => $is_author ? 1 : 0,
        can_edit           => $can_edit ? 1 : 0,
        publication_status => $node->publication_status // 'unknown',
        collaborators      => $collaborators,
        parent_e2node      => $parent_e2node,
        createtime         => $node->createtime
    };
}

# Edit displaytype - drafts are edited inline on the display page
sub edit {
    my ($self, $REQUEST, $node) = @_;
    return $self->display($REQUEST, $node);
}

1;
