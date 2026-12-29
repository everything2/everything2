use Object::Pad;

class Everything::Controller::debatecomment :isa(Everything::Controller);

use namespace::autoclean;
use Everything::AtomFeed;

# Controller for debatecomment nodes (usergroup discussions)
# Debatecomments are threaded discussion nodes with:
# - Usergroup-restricted access (only members can view/post)
# - Nested reply structure (parent_debatecomment, root_debatecomment)
# - Read/unread tracking via lastreaddebate table
# - Display modes: full, compact

# Check if user can access the debatecomment based on root's restricted field
sub _check_access {
    my ($self, $user, $node) = @_;
    # The rule lives on the node (Everything::Node::debatecomment::can_access).
    return 0 unless $node && $node->can('can_access');
    return $node->can_access($user);
}

# Update the last read timestamp for this discussion
sub _update_last_read {
    my ($self, $user_id, $root_id) = @_;

    my $DB = $self->DB;

    # Check if entry exists
    my $lastread = $DB->sqlSelect("dateread", "lastreaddebate",
        "user_id=$user_id AND debateroot_id=$root_id");

    if ($lastread) {
        $DB->sqlUpdate("lastreaddebate", {-dateread => "NOW()"},
            "user_id=$user_id AND debateroot_id=$root_id");
    } else {
        $DB->sqlInsert("lastreaddebate", {
            user_id => $user_id,
            debateroot_id => $root_id,
            -dateread => "NOW()"
        });
    }
    return;
}

# Build nested children structure recursively
sub _build_children {
    my ($self, $node, $display_mode) = @_;

    my @children;
    my $group = $node->NODEDATA->{group} || [];

    foreach my $child_id (@$group) {
        my $child = $self->APP->node_by_id($child_id);
        next unless $child;

        my $author = $self->APP->node_by_id($child->NODEDATA->{author_user});

        my $child_data = {
            node_id => int($child_id),
            title => $child->title,
            createtime => $child->NODEDATA->{createtime},
            author => $author ? {
                node_id => int($child->NODEDATA->{author_user}),
                title => $author->title
            } : undef,
        };

        # Include doctext for full display mode
        if ($display_mode eq 'full') {
            $child_data->{doctext} = $child->NODEDATA->{doctext} || '';
        }

        # Recursively get children's children
        $child_data->{children} = $self->_build_children($child, $display_mode);

        push @children, $child_data;
    }

    return \@children;
}

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $user_id = $user->node_id;

    # Check access
    my $can_access = $self->_check_access($user, $node);

    unless ($can_access) {
        # Return permission denied
        # Note: user info available globally via e2.user - no need to duplicate in contentData
        my $content_data = {
            type => 'debatecomment',
            permission_denied => 1
        };

        return $self->render_react_page($REQUEST, $node, $content_data);
    }

    # Determine display mode
    my $display_mode = 'full';

    # Get root and parent info
    my $root_id = $node->NODEDATA->{root_debatecomment} || $node->node_id;
    my $root = $self->APP->node_by_id($root_id);
    my $parent_id = $node->NODEDATA->{parent_debatecomment};
    my $parent = $parent_id ? $self->APP->node_by_id($parent_id) : undef;

    # Get usergroup info
    my $restricted_id = $root ? ($root->NODEDATA->{restricted} || 923653) : 923653;
    if ($restricted_id == 0) { $restricted_id = 923653; }
    elsif ($restricted_id == 1) { $restricted_id = 114; }
    my $usergroup = $self->DB->getNodeById($restricted_id);

    # Update last read timestamp if viewing root node
    if ($node->node_id == $root_id && !$user->is_guest) {
        $self->_update_last_read($user_id, $root_id);
    }

    # Get author info
    my $author = $self->APP->node_by_id($node->NODEDATA->{author_user});

    # Build children recursively
    my $children = $self->_build_children($node, $display_mode);

    # Can edit if author or admin
    my $can_edit = $user->is_admin ||
        (!$user->is_guest && $node->NODEDATA->{author_user} == $user_id);

    # Build content data
    my $content_data = {
        type => 'debatecomment',
        debatecomment => {
            node_id => int($node->node_id),
            title => $node->title,
            doctext => $node->NODEDATA->{doctext} || '',
            createtime => $node->NODEDATA->{createtime},
            parent_debatecomment => int($parent_id || 0),
            root_debatecomment => int($root_id),
            restricted => int($restricted_id),
            author => $author ? {
                node_id => int($node->NODEDATA->{author_user}),
                title => $author->title
            } : undef
        },
        root => $root ? {
            node_id => int($root_id),
            title => $root->title,
            restricted => int($root->NODEDATA->{restricted} || 923653)
        } : undef,
        usergroup => $usergroup ? {
            node_id => int($restricted_id),
            title => $usergroup->{title}
        } : undef,
        parent => $parent ? {
            node_id => int($parent_id),
            title => $parent->title
        } : undef,
        children => $children,
        can_access => 1,
        can_edit => $can_edit ? 1 : 0,
        can_reply => ($can_access && !$user->is_guest) ? 1 : 0,
        display_mode => $display_mode,
        is_root => ($node->node_id == $root_id) ? 1 : 0
        # Note: user info available globally via e2.user - no need to duplicate in contentData
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

sub compact {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $user_id = $user->node_id;

    # Check access
    my $can_access = $self->_check_access($user, $node);

    unless ($can_access) {
        # Same permission denied as display
        return $self->display($REQUEST, $node);
    }

    # Get root and parent info
    my $root_id = $node->NODEDATA->{root_debatecomment} || $node->node_id;
    my $root = $self->APP->node_by_id($root_id);
    my $parent_id = $node->NODEDATA->{parent_debatecomment};
    my $parent = $parent_id ? $self->APP->node_by_id($parent_id) : undef;

    # Get usergroup info
    my $restricted_id = $root ? ($root->NODEDATA->{restricted} || 923653) : 923653;
    if ($restricted_id == 0) { $restricted_id = 923653; }
    elsif ($restricted_id == 1) { $restricted_id = 114; }
    my $usergroup = $self->DB->getNodeById($restricted_id);

    # Update last read timestamp if viewing root node
    if ($node->node_id == $root_id && !$user->is_guest) {
        $self->_update_last_read($user_id, $root_id);
    }

    # Get author info
    my $author = $self->APP->node_by_id($node->NODEDATA->{author_user});

    # Build children recursively (compact mode - no doctext)
    my $children = $self->_build_children($node, 'compact');

    # Can edit if author or admin
    my $can_edit = $user->is_admin ||
        (!$user->is_guest && $node->NODEDATA->{author_user} == $user_id);

    # Build content data (no doctext in compact mode)
    my $content_data = {
        type => 'debatecomment',
        debatecomment => {
            node_id => int($node->node_id),
            title => $node->title,
            createtime => $node->NODEDATA->{createtime},
            parent_debatecomment => int($parent_id || 0),
            root_debatecomment => int($root_id),
            restricted => int($restricted_id),
            author => $author ? {
                node_id => int($node->NODEDATA->{author_user}),
                title => $author->title
            } : undef
        },
        root => $root ? {
            node_id => int($root_id),
            title => $root->title,
            restricted => int($root->NODEDATA->{restricted} || 923653)
        } : undef,
        usergroup => $usergroup ? {
            node_id => int($restricted_id),
            title => $usergroup->{title}
        } : undef,
        parent => $parent ? {
            node_id => int($parent_id),
            title => $parent->title
        } : undef,
        children => $children,
        can_access => 1,
        can_edit => $can_edit ? 1 : 0,
        can_reply => ($can_access && !$user->is_guest) ? 1 : 0,
        display_mode => 'compact',
        is_root => ($node->node_id == $root_id) ? 1 : 0
        # Note: user info available globally via e2.user - no need to duplicate in contentData
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

sub edit {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $user_id = $user->node_id;

    # Check access
    my $can_access = $self->_check_access($user, $node);

    # Check if user can edit (author or admin)
    my $can_edit = $user->is_admin ||
        (!$user->is_guest && $node->NODEDATA->{author_user} == $user_id);

    unless ($can_access && $can_edit) {
        # Return permission denied
        # Note: user info available globally via e2.user - no need to duplicate in contentData
        my $content_data = {
            type => 'debatecommentEdit',
            permission_denied => 1,
            mode => 'edit'
        };

        return $self->render_react_page($REQUEST, $node, $content_data);
    }

    # Get root and usergroup info
    my $root_id = $node->NODEDATA->{root_debatecomment} || $node->node_id;
    my $root = $self->APP->node_by_id($root_id);

    my $restricted_id = $root ? ($root->NODEDATA->{restricted} || 923653) : 923653;
    if ($restricted_id == 0) { $restricted_id = 923653; }
    elsif ($restricted_id == 1) { $restricted_id = 114; }
    my $usergroup = $self->DB->getNodeById($restricted_id);

    # Get author info
    my $author = $self->APP->node_by_id($node->NODEDATA->{author_user});

    # Build content data
    my $content_data = {
        type => 'debatecommentEdit',
        mode => 'edit',
        debatecomment => {
            node_id => int($node->node_id),
            title => $node->title,
            doctext => $node->NODEDATA->{doctext} || '',
            author => $author ? {
                node_id => int($node->NODEDATA->{author_user}),
                title => $author->title
            } : undef
        },
        root => $root ? {
            node_id => int($root_id),
            title => $root->title
        } : undef,
        usergroup => $usergroup ? {
            node_id => int($restricted_id),
            title => $usergroup->{title}
        } : undef
        # Note: user info available globally via e2.user - no need to duplicate in contentData
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

sub replyto {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;

    # Check access
    my $can_access = $self->_check_access($user, $node);

    # Guests can't reply
    if ($user->is_guest || !$can_access) {
        # Note: user info available globally via e2.user - no need to duplicate in contentData
        my $content_data = {
            type => 'debatecommentReplyto',
            permission_denied => 1,
            mode => 'replyto'
        };

        return $self->render_react_page($REQUEST, $node, $content_data);
    }

    # Get root and usergroup info
    my $root_id = $node->NODEDATA->{root_debatecomment} || $node->node_id;
    my $root = $self->APP->node_by_id($root_id);

    my $restricted_id = $root ? ($root->NODEDATA->{restricted} || 923653) : 923653;
    if ($restricted_id == 0) { $restricted_id = 923653; }
    elsif ($restricted_id == 1) { $restricted_id = 114; }
    my $usergroup = $self->DB->getNodeById($restricted_id);

    # Get parent author info
    my $author = $self->APP->node_by_id($node->NODEDATA->{author_user});

    # Build content data - parent is the node we're replying to
    my $content_data = {
        type => 'debatecommentReplyto',
        mode => 'replyto',
        debatecomment => {
            node_id => int($node->node_id),
            title => $node->title,
            doctext => $node->NODEDATA->{doctext} || '',
            author => $author ? {
                node_id => int($node->NODEDATA->{author_user}),
                title => $author->title
            } : undef
        },
        parent => {
            node_id => int($node->node_id),
            title => $node->title,
            doctext => $node->NODEDATA->{doctext} || '',
            author => $author ? {
                node_id => int($node->NODEDATA->{author_user}),
                title => $author->title
            } : undef
        },
        root => $root ? {
            node_id => int($root_id),
            title => $root->title
        } : undef,
        usergroup => $usergroup ? {
            node_id => int($restricted_id),
            title => $usergroup->{title}
        } : undef
        # Note: user info available globally via e2.user - no need to duplicate in contentData
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

# Generate Atom feed for a debatecomment thread
sub atom {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;

    # Check access
    my $can_access = $self->_check_access($user, $node);

    unless ($can_access) {
        # Return 403 for atom feeds
        return [$self->HTTP_FORBIDDEN, "Access denied", {type => 'text/plain'}];
    }

    # Get root debatecomment
    my $root_id = $node->NODEDATA->{root_debatecomment} || $node->node_id;
    my $root = $self->APP->node_by_id($root_id);

    unless ($root) {
        return [$self->HTTP_NOT_FOUND, "Discussion not found", {type => 'text/plain'}];
    }

    # Get usergroup info for feed title
    my $restricted_id = $root->NODEDATA->{restricted} || 923653;
    if ($restricted_id == 0) { $restricted_id = 923653; }
    elsif ($restricted_id == 1) { $restricted_id = 114; }
    my $usergroup = $self->DB->getNodeById($restricted_id);
    my $usergroup_title = $usergroup ? $usergroup->{title} : 'Discussion';

    # The replies, newest first, and then what they reply to
    my $host    = 'https://' . Everything::AtomFeed->host;
    my @entries = grep { $_ } map { $self->APP->node_by_id($_) } (sort { $b <=> $a } $root->reply_ids), $root_id;
    my $xml = Everything::AtomFeed->xml(
        title   => $usergroup_title . ': ' . $root->title,
        id      => "$host/?node_id=$root_id",
        page    => "$host/?node_id=$root_id",
        self    => "$host/?node_id=$root_id&displaytype=atom",
        updated => $entries[0]->NODEDATA->{createtime},
        url_of  => sub { my ($comment) = @_; return "$host/?node_id=" . $comment->node_id },
        entries => \@entries,
    );

    return [$self->HTTP_OK, $xml, {type => 'application/atom+xml', charset => 'utf-8'}];
}

1;
