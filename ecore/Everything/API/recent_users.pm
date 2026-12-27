package Everything::API::recent_users;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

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
        my $user = $DB->getNodeById($id) or next;
        my $hidden = $APP->getParameter($user, 'hide_chatterbox_staff_symbol');
        push @users, {
            user_id   => int($id),
            username  => $user->{title},
            is_admin  => !$hidden && $APP->isAdmin($user) ? 1 : 0,
            is_editor => !$hidden && $APP->isEditor($user, 'nogods') ? 1 : 0,
            is_chanop => $APP->isChanop($user, 'nogods') ? 1 : 0,
        };
    }

    return [$self->HTTP_OK, { success => 1, users => \@users }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::new_users>, L<Everything::PureGates>

=cut
