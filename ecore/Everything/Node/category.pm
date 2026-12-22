package Everything::Node::category;
use Moose;
extends 'Everything::Node::document';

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

__PACKAGE__->meta->make_immutable;
1;
