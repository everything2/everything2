package Everything::API::list_nodes;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::list_nodes - API for listing nodes by type

=head1 DESCRIPTION

Provides API endpoint for the List Nodes of Type tool.

=head1 METHODS

=head2 routes

Define API routes.

=cut

# Types whose nodes each carry their own read rule (Everything::Node::*::can_read_node); small
# enough to check row by row.
my %ROW_CHECKED = map { $_ => 1 } qw(debate debatecomment collaboration);

=head2 hidden_types($user)

The node types List Nodes of Type does not list for this (blessed) user, as a hashref of type
titles. Shared by the type menu and the list.

=cut

sub hidden_types {
    my ($user) = @_;
    my %hidden = map { $_ => 1 } qw(user e2node writeup draft);
    unless ( $user->is_admin ) {
        $hidden{restricted_superdoc} = 1;
        $hidden{$_} = 1 for $user->is_editor ? () : qw(oppressor_superdoc debate debatecomment);
    }
    return \%hidden;
}

sub routes {
    return {
        "types" => "types",
        "list" => "list"
    };
}

=head2 types($REQUEST)

What the page opens with: C<node_types>, the types this user may list, and C<default_type>, the one they
picked last (0 for none, or one they can't list).

GET /api/list_nodes/types

=cut

sub types {
    my ($self, $REQUEST) = @_;
    my $USER = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Access denied' }]
        unless $USER->is_editor || $USER->is_developer;

    my $hidden = hidden_types($USER);
    my $rows = $self->DB->{dbh}->selectall_arrayref(
        'SELECT node_id, title FROM node JOIN nodetype ON node_id = nodetype_id ORDER BY title', { Slice => {} });
    my @types = map { { node_id => int($_->{node_id}), title => $_->{title} } } grep { !$hidden->{ $_->{title} } } @$rows;

    my ($last) = ($USER->VARS->{ListNodesOfType_Type} // '') =~ /\A(\d{1,10})\z/;
    $last = 0 unless $last && grep { $_->{node_id} == $last } @types;

    return [$self->HTTP_OK, { success => 1, node_types => \@types, default_type => int($last) }];
}

=head2 list($REQUEST)

Returns list of nodes for the specified node type with filtering and sorting.

GET /api/list_nodes/list?type_id=14&sort1=nameA&offset=0

=cut

sub list {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;
    my $USER = $REQUEST->user;

    # Security check - editors (includes admins) or developers
    unless ($USER->is_editor || $USER->is_developer) {
        return [$self->HTTP_OK, {
            success => 0,
            error => 'Access denied'
        }];
    }

    my $is_admin = $USER->is_admin;
    my $is_editor = $USER->is_editor;

    # Get parameters
    my $type_id = $REQUEST->param('type_id');
    my $sort1 = $REQUEST->param('sort1') || '0';
    my $sort2 = $REQUEST->param('sort2') || '0';
    my $filter_user = $REQUEST->param('filter_user');
    my $filter_user_not = $REQUEST->param('filter_user_not') ? 1 : 0;
    my $offset = $REQUEST->param('offset');
    $offset = ( defined $offset && $offset =~ /\A\d{1,9}\z/ ) ? int($offset) : 0;

    # Validate type_id
    unless ($type_id && $type_id =~ /^[1-9]\d*$/) {
        return [$self->HTTP_OK, {
            success => 0,
            error => 'Invalid type ID'
        }];
    }

    # Only the types the List Nodes of Type page offers this user
    my $type_node = $DB->getNodeById($type_id);
    my $is_type = $DB->sqlSelect( 'nodetype_id', 'nodetype', 'nodetype_id=' . int($type_id) );
    my $type_title = ( $type_node && $is_type ) ? $type_node->{title} : '';
    if ( !$type_title || hidden_types($USER)->{$type_title} ) {
        return [$self->HTTP_OK, {
            success => 0,
            error => 'Invalid type ID'
        }];
    }

    # Determine page size based on role
    my $page_size = $is_admin ? 100 : ($is_editor ? 75 : 60);

    # Build sort clause
    my %sort_map = (
        '0'       => '',
        'idA'     => 'node_id ASC',
        'idD'     => 'node_id DESC',
        'nameA'   => 'title ASC',
        'nameD'   => 'title DESC',
        'authorA' => 'author_user ASC',
        'authorD' => 'author_user DESC',
        'createA' => 'createtime ASC',
        'createD' => 'createtime DESC'
    );

    my @sort_parts;
    for my $sort_key ($sort1, $sort2) {
        next unless exists $sort_map{$sort_key};
        my $sort_sql = $sort_map{$sort_key};
        next unless $sort_sql;
        push @sort_parts, $sort_sql;
    }
    my $sort_clause = @sort_parts ? ' ORDER BY ' . join(', ', @sort_parts) : '';

    # Build filter clause
    my $filter_clause = '';
    my $filter_user_node;
    if ($filter_user) {
        $filter_user_node = $DB->getNode($filter_user, 'user')
                         || $DB->getNode($filter_user, 'usergroup');
        if ($filter_user_node) {
            my $op = $filter_user_not ? '!=' : '=';
            $filter_clause = " AND author_user $op " . $filter_user_node->{node_id};
        }
    }

    my ( $total, $rows );
    if ( $ROW_CHECKED{$type_title} && !$is_admin ) {
        # Nodes of this type each have their own read rule: list and count only those this
        # user can read
        my $ids = $DB->{dbh}->selectcol_arrayref(
            "SELECT node_id FROM node WHERE type_nodetype = ? $filter_clause $sort_clause", {}, $type_id );
        my @readable = grep { my $n = $self->APP->node_by_id($_); $n && $n->can_read_node($USER) } @{ $ids || [] };
        $total = scalar @readable;
        my @page = grep { defined } @readable[ $offset .. $offset + $page_size - 1 ];
        $rows = [];
        if (@page) {
            my %order = map { $page[$_] => $_ } 0 .. $#page;
            my $sth = $DB->{dbh}->prepare( 'SELECT node_id, title, author_user, createtime FROM node WHERE node_id IN ('
                . join( ',', map { int } @page ) . ')' );
            $sth->execute;
            while ( my $row = $sth->fetchrow_hashref ) { push @$rows, $row }
            @$rows = sort { $order{ $a->{node_id} } <=> $order{ $b->{node_id} } } @$rows;
        }
    }
    else {
        my $sth = $DB->{dbh}->prepare("SELECT COUNT(*) FROM node WHERE type_nodetype = ? $filter_clause");
        $sth->execute($type_id);
        ($total) = $sth->fetchrow;

        $sth = $DB->{dbh}->prepare("SELECT node_id, title, author_user, createtime FROM node WHERE type_nodetype = ? $filter_clause $sort_clause LIMIT ?, ?");
        $sth->execute( $type_id, $offset, $page_size );
        $rows = [];
        while ( my $row = $sth->fetchrow_hashref ) { push @$rows, $row }
    }

    my @nodes;
    foreach my $row (@$rows) {
        my $author = $DB->getNodeById($row->{author_user});

        push @nodes, {
            node_id => $row->{node_id},
            title => $row->{title},
            author_user => $row->{author_user},
            author_name => (ref $author) ? $author->{title} : 'unknown',  # getNodeById(-1) returns the "-1" superuser sentinel string, not a node
            createtime => $row->{createtime},
            can_edit => ($is_admin || ($row->{author_user} == $USER->node_id)) ? 1 : 0
        };
    }

    return [$self->HTTP_OK, {
        success => 1,
        nodes => \@nodes,
        total => $total,
        offset => $offset,
        page_size => $page_size,
        type_name => $type_node ? $type_node->{title} : 'unknown',
        type_id => $type_id,
        filter_user_name => $filter_user_node ? $filter_user_node->{title} : undef,
        filter_user_not => $filter_user_not ? 1 : 0
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>

=cut
