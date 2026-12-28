use Object::Pad;

class Everything::Node::category :isa(Everything::Node::document);

# Who may edit a category: its title page, description, order and entries. Editors, for every
# category; otherwise the maintainer, or a member of the usergroup that maintains it. A public
# category (maintained by Guest User) is open for adding to, but only editors edit it.
sub can_edit {
    my ( $self, $user ) = @_;

    return 0 if !$user || $user->is_guest;
    return 1 if $user->is_editor || $user->is_admin;

    my $maintainer = $self->NODEDATA->{author_user} || 0;
    return 0 if $self->is_public;
    return 1 if $maintainer == $user->node_id;
    return ( grep { $_->node_id == $maintainer } @{ $user->usergroup_memberships || [] } ) ? 1 : 0;
}

# Who may add things to it: editors, and otherwise members of Level 2 or above if it's public, their own, or
# maintained by a usergroup they're in (#4872)
sub can_add_to {
    my ( $self, $user ) = @_;
    return $user && $self->takes_from( $user, $self->author_user );
}

# The same for a category maintained by $maintainer_id, for lists that have only looked that up
sub takes_from {
    my ( $class, $user, $maintainer_id ) = @_;

    return 0 unless $user->can_add_to_categories;
    return 1 if $user->is_editor;
    return 1 if $maintainer_id == $class->CONF->guest_user || $maintainer_id == $user->node_id;

    my $maintainer = $class->APP->node_by_id($maintainer_id);
    return $maintainer && $maintainer->isa('Everything::Node::usergroup') ? $user->in_group($maintainer) : 0;
}

# Where $node is in it, for links to the next and the previous: { position, total, prev_node, next_node }
sub place_of {
    my ( $self, $node ) = @_;

    my $entries = $self->DB->{dbh}->selectall_arrayref(
        'SELECT to_node AS node_id, entry.title, type.title AS type
           FROM links JOIN node AS entry ON entry.node_id = to_node JOIN node AS type ON type.node_id = entry.type_nodetype
          WHERE from_node = ? AND linktype = ? ORDER BY food, entry.title',
        { Slice => {} }, $self->node_id, $self->APP->node_by_name( 'category', 'linktype' )->node_id ) || [];

    my ($at) = grep { $entries->[$_]{node_id} == $node->node_id } 0 .. $#$entries;
    return { position => 0, total => scalar @$entries, prev_node => undef, next_node => undef } unless defined $at;
    return {
        position  => $at + 1,
        total     => scalar @$entries,
        prev_node => $at ? $entries->[ $at - 1 ] : undef,
        next_node => $entries->[ $at + 1 ],
    };
}

# Maintained by Guest User: any member of Level 2 or above can add to it
sub is_public {
    my ($self) = @_;
    return ( $self->NODEDATA->{author_user} || 0 ) == $self->CONF->guest_user ? 1 : 0;
}

# Custom meta description for category pages
sub metadescription {
    my ($self) = @_;

    my $title = $self->title;
    my $member_count = $self->_get_member_count();

    # Build description based on category content
    my $desc;
    if ($member_count > 0) {
        $desc = "\"$title\" - A curated collection of $member_count ";
        $desc .= $member_count == 1 ? "item" : "items";
        $desc .= " on Everything2. Browse related writings, discussions, and creative works organized by topic.";
    } else {
        $desc = "\"$title\" - A category on Everything2. Everything2 is a community for fiction, nonfiction, poetry, reviews, and more.";
    }

    return $desc;
}

# Get the number of members in this category
sub _get_member_count {
    my ($self) = @_;

    my $category_linktype = $self->DB->getNode('category', 'linktype');
    return 0 unless $category_linktype;

    my $count = $self->DB->sqlSelect(
        'COUNT(*)',
        'links',
        'from_node = ' . $self->node_id . ' AND linktype = ' . $category_linktype->{node_id}
    );

    return $count || 0;
}

1;
