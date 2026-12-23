package Everything::Controller::writeup;

use Moose;
extends 'Everything::Controller';

# Controller for writeup nodes
# Builds React data directly without a Page class intermediary.
# All writeups use this single controller regardless of their title.

sub display {
    my ( $self, $REQUEST, $node ) = @_;
    return $self->_render_writeup($REQUEST, $node);
}

sub edit {
    my ( $self, $REQUEST, $node ) = @_;

    my $user = $REQUEST->user;

    # The author and editors can edit; everyone else reads
    unless ( !$user->is_guest && ( $node->author_user == $user->node_id || $user->is_editor ) ) {
        return $self->display( $REQUEST, $node );
    }

    return $self->_render_writeup($REQUEST, $node, { start_in_edit_mode => \1 });
}

# Shared rendering logic for display and edit
sub _render_writeup {
    my ( $self, $REQUEST, $node, $extra_content_data ) = @_;

    my $user = $REQUEST->user;

    # Build writeup data using Node methods
    my $writeup = $node->single_writeup_display($user);

    # Build user permissions data. The fields shared with the e2node
    # controller (safety prefs, author-since toggle, etc.) come from the
    # base class to keep the two writeup-rendering paths in sync; adding a
    # new pref in one place would otherwise silently miss the other.
    my $user_data = $self->build_writeup_viewer_data($user);
    $user_data->{is_admin} = $user->is_admin ? 1 : 0;

    # Get parent e2node data for:
    # 1. Editing (editors or writeup owner)
    # 2. Adding new writeups (any logged-in user who doesn't have one yet)
    my $parent_e2node_data;
    my $parent_node;
    if ( !$user->is_guest ) {
        $parent_node = $node->parent;
        if ( $parent_node && !UNIVERSAL::isa($parent_node, "Everything::Node::null") ) {
            $parent_e2node_data = $parent_node->json_display($user);
        }
    }

    # Check if user has an existing draft for the parent e2node title
    my $existing_draft;
    if ( !$user->is_guest && $parent_node && !UNIVERSAL::isa($parent_node, "Everything::Node::null") ) {
        my $DB         = $self->DB;
        my $draft_type = $DB->getType('draft');
        if ($draft_type) {
            my $draft_row = $DB->{dbh}->selectrow_hashref(
                q|SELECT node.node_id, node.title, document.doctext
                  FROM node
                  JOIN document ON document.document_id = node.node_id
                  WHERE node.title = ?
                  AND node.type_nodetype = ?
                  AND node.author_user = ?
                  LIMIT 1|,
                {},
                $parent_node->title,
                $draft_type->{node_id},
                $user->node_id
            );
            if ($draft_row) {
                $existing_draft = {
                    node_id => $draft_row->{node_id},
                    title   => $draft_row->{title},
                    doctext => $draft_row->{doctext} // ''
                };
            }
        }
    }

    # Get categories containing this writeup (with prev/next navigation)
    my $writeup_categories = $self->APP->get_node_categories($node->node_id);

    # Get categories containing the parent e2node (if available)
    my $parent_categories = [];
    if ($parent_node && !UNIVERSAL::isa($parent_node, "Everything::Node::null")) {
        $parent_categories = $self->APP->get_node_categories($parent_node->node_id);
    }

    # Build contentData for React
    my $content_data = {
        type              => 'writeup',
        writeup           => $writeup,
        user              => $user_data,
        categories        => $writeup_categories,
        parent_categories => $parent_categories
    };

    # Add parent e2node if available (for E2 Node Tools modal)
    $content_data->{parent_e2node} = $parent_e2node_data if $parent_e2node_data;

    # Add existing draft if found (for continuing draft on parent e2node)
    $content_data->{existing_draft} = $existing_draft if $existing_draft;

    # Merge in any extra content data (e.g., start_in_edit_mode)
    if ($extra_content_data) {
        $content_data = { %$content_data, %$extra_content_data };
    }

    return $self->render_react_page($REQUEST, $node, $content_data);
}

sub xml {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    return $self->xml_not_readable unless $node->can_read_node($user);

    # Check if user can update node (determines whether to show reputation)
    # Mirrors the logic from htmlpage::writeup_xml_page
    my $can_update = $self->DB->canUpdateNode($user->NODEDATA, $node->NODEDATA);

    # Generate XML, hiding reputation if user can't update the node
    my $xml = $can_update
        ? $node->to_xml([])
        : $node->to_xml(['reputation', 'totalvotes']);

    my $content = qq|<?xml version="1.0" standalone="yes"?>\n$xml|;

    return [$self->HTTP_OK, $content, {type => 'application/xml'}];
}

__PACKAGE__->meta->make_immutable();
1;
