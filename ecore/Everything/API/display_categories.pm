package Everything::API::display_categories;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::display_categories - the list of categories

=head1 DESCRIPTION

  GET /api/display_categories?p=<page, from 0>&m=<maintainer>&o=<order>

Public. 50 to a page, by category name, or by maintainer with C<o=m>. C<m> is a user or usergroup
name; an unknown one lists everything, and comes back as an empty C<maintainerName>.
C<can_contribute> is for the viewer, by the category API's own rule (#4872).

=cut

my $PAGE_SIZE = 50;

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $APP  = $self->APP;
    my $DB   = $self->DB;
    my $USER = $REQUEST->user->NODEDATA;

    my ($page) = ($REQUEST->param('p') || '') =~ /\A\s*([0-9]{1,6})/;
    $page = int($page || 0);

    my $maintainer_name = $REQUEST->param('m') // '';
    $maintainer_name =~ s/^\s+|\s+$//g;
    my $order = $REQUEST->param('o') // '';

    my $restrict = '';
    if (length $maintainer_name) {
        my $maintainer = $DB->getNode($maintainer_name, 'user') || $DB->getNode($maintainer_name, 'usergroup');
        if ($maintainer) { $restrict = 'AND n.author_user = ' . int($maintainer->{node_id}) }
        else             { $maintainer_name = '' }
    }

    my $order_by      = $order eq 'm' ? 'a.title, n.title' : 'n.title, a.title';
    my $category_type = int($DB->getType('category')->{node_id});
    my $group_type    = $DB->getType('usergroup')->{node_id};
    my $start_at      = $page * $PAGE_SIZE;
    my $fetch         = $PAGE_SIZE + 1;    # one row past the page tells whether there's a next one

    my $sth = $DB->{dbh}->prepare(qq{
        SELECT n.node_id, n.title, n.author_user, a.title AS maintainer, a.type_nodetype AS maintainer_type
        FROM node n
        JOIN node a ON n.author_user = a.node_id
        WHERE n.type_nodetype = $category_type
        $restrict
        AND n.title NOT LIKE '%\\_root'
        ORDER BY $order_by
        LIMIT $start_at, $fetch
    });
    $sth->execute;

    my $can_add_any = $APP->can_add_to_categories($USER);
    my $guest_user  = $self->CONF->guest_user;
    my $has_more    = 0;
    my @categories;
    while (my $row = $sth->fetchrow_hashref) {
        if (@categories >= $PAGE_SIZE) { $has_more = 1; last }
        my $is_public = $guest_user == $row->{author_user};
        my $can_contribute = $can_add_any
            && $APP->can_add_to_category($USER, { author_user => $row->{author_user} });

        push @categories, {
            node_id         => int($row->{node_id}),
            title           => $row->{title},
            maintainer_id   => int($row->{author_user}),
            maintainer_name => $is_public ? 'Everyone' : $row->{maintainer},
            is_public       => $is_public ? \1 : \0,
            is_usergroup    => $row->{maintainer_type} == $group_type ? \1 : \0,
            can_contribute  => $can_contribute ? \1 : \0,
        };
    }
    $sth->finish;

    return [$self->HTTP_OK, {
        success        => 1,
        categories     => \@categories,
        page           => 0 + $page,
        pageSize       => $PAGE_SIZE,
        hasMore        => $has_more ? \1 : \0,
        maintainerName => $maintainer_name,
        sortOrder      => $order,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
