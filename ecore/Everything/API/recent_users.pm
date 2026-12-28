use Object::Pad;

class Everything::API::recent_users :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::recent_users - who has been here in the last 24 hours

=head1 DESCRIPTION

  GET /api/recent_users

Editors only. By name, with the staff symbols they show (a member can hide C<@> and C<$>, not C<+>).

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my ($DB, $APP) = ($self->DB, $self->APP);

    return [$self->HTTP_OK, { success => 0, error => 'Editors only' }] unless $REQUEST->user->is_editor;

    my $ids = $DB->{dbh}->selectcol_arrayref(q{
        SELECT user_id FROM user JOIN node ON node_id = user_id
        WHERE lasttime >= DATE_SUB(NOW(), INTERVAL 1 DAY)
        ORDER BY node.title
    });

    my @users;
    foreach my $id (@$ids) {
        my $user = $APP->node_by_id($id) or next;
        my $hidden = $APP->getParameter($user->NODEDATA, 'hide_chatterbox_staff_symbol');
        push @users, {
            user_id   => int($id),
            username  => $user->title,
            is_admin  => !$hidden && $user->is_admin ? 1 : 0,
            is_editor => !$hidden && $user->in_group('Content Editors') ? 1 : 0,
            is_chanop => $user->in_group('chanops'),
        };
    }

    return [$self->HTTP_OK, { success => 1, users => \@users }];
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::new_users>, L<Everything::PureGates>

=cut
