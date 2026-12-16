package Everything::Page::display_categories;

use Moose;
extends 'Everything::Page';

use Readonly;
Readonly my $PAGE_SIZE => 50;

sub buildReactData {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    my $USER = $user->NODEDATA;
    my $cgi = $REQUEST->cgi;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Who can add where: the same rule the category API enforces (#4872)
    my $can_add_any = $APP->can_add_to_categories($USER);
    my $guest_user_id = $Everything::CONF->guest_user;

    # Get query parameters
    my $page = int($cgi->param('p') || 0);
    $page = 0 if $page < 0;

    my $maintainer_name = $cgi->param('m') // '';
    $maintainer_name =~ s/^\s+|\s+$//g;

    my $order = $cgi->param('o') // '';

    # Get type IDs
    my $user_type = $DB->getType('user');
    my $usergroup_type = $DB->getType('usergroup');
    my $category_type = $DB->getType('category');

    # Resolve maintainer if specified
    my $maintainer_id = 0;
    my $maintainer_type = '';
    if (length($maintainer_name) > 0) {
        my $maintainer = $DB->getNode($maintainer_name, 'user');
        if ($maintainer && $maintainer->{node_id}) {
            $maintainer_id = $maintainer->{node_id};
            $maintainer_type = 'user';
        } else {
            $maintainer = $DB->getNode($maintainer_name, 'usergroup');
            if ($maintainer && $maintainer->{node_id}) {
                $maintainer_id = $maintainer->{node_id};
                $maintainer_type = 'usergroup';
            } else {
                # Invalid maintainer name - reset
                $maintainer_name = '';
            }
        }
    }

    # Build ORDER BY clause
    my $order_by = 'n.title, a.title';
    $order_by = 'a.title, n.title' if $order eq 'm';

    # Build WHERE clause
    my $author_restrict = '';
    $author_restrict = "AND n.author_user = $maintainer_id" if $maintainer_id > 0;

    my $start_at = $page * $PAGE_SIZE;
    # One row past the page tells us whether a next page exists (a full last page
    # used to offer an empty next one).
    my $fetch = $PAGE_SIZE + 1;

    # Query categories
    my $sql = qq{
        SELECT n.node_id, n.title, n.author_user,
               a.title AS maintainer,
               a.type_nodetype AS maintainer_type
        FROM node n
        JOIN node a ON n.author_user = a.node_id
        WHERE n.type_nodetype = $category_type->{node_id}
        $author_restrict
        AND n.title NOT LIKE '%\\_root'
        ORDER BY $order_by
        LIMIT $start_at, $fetch
    };

    my $sth = $DB->{dbh}->prepare($sql);
    $sth->execute();

    my @categories;
    my $has_more = 0;
    while (my $row = $sth->fetchrow_hashref) {
        if (@categories >= $PAGE_SIZE) { $has_more = 1; last; }
        my $is_public = ($guest_user_id == $row->{author_user});
        my $is_usergroup = ($row->{maintainer_type} == $usergroup_type->{node_id});

        my $can_contribute = $can_add_any
            && $APP->can_add_to_category($USER, { author_user => $row->{author_user} });

        push @categories, {
            node_id => int($row->{node_id}),
            title => $row->{title},
            maintainer_id => int($row->{author_user}),
            maintainer_name => $is_public ? 'Everyone' : $row->{maintainer},
            is_public => $is_public ? \1 : \0,
            is_usergroup => $is_usergroup ? \1 : \0,
            can_contribute => $can_contribute ? \1 : \0,
        };
    }
    $sth->finish;


    return {
        displayCategories => {
            categories => \@categories,
            page => $page,
            pageSize => $PAGE_SIZE,
            hasMore => $has_more ? \1 : \0,
            maintainerName => $maintainer_name,
            sortOrder => $order,
        }
    };
}

__PACKAGE__->meta->make_immutable;

1;
