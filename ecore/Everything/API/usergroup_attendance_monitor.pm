package Everything::API::usergroup_attendance_monitor;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::usergroup_attendance_monitor - usergroup members who have been away over a year

=head1 DESCRIPTION

  GET /api/usergroup_attendance_monitor

Admins only. Each member by name, with their groups and whether they ignore each group's messages.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'This page is restricted to administrators.' }]
        unless $REQUEST->user->is_admin;

    my %groups_of;
    foreach my $id (@{ $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM node WHERE type_nodetype = ?', undef, $DB->getType('usergroup')->{node_id}) }) {
        my $group = $DB->getNodeById($id) or next;
        push @{ $groups_of{$_} }, $group for @{ $group->{group} || [] };
    }

    my @away;
    foreach my $id (keys %groups_of) {
        next unless $DB->sqlSelect('user_id', 'user', 'user_id=' . int($id) . ' AND TO_DAYS(NOW()) - TO_DAYS(lasttime) > 365');
        my $member = $DB->getNodeById($id) or next;
        push @away, {
            user_id    => int($id),
            user_title => $member->{title},
            groups     => [ map { {
                group_id    => int($_->{node_id}),
                group_title => $_->{title},
                is_ignored  => $DB->sqlSelect('messageignore_id', 'messageignore', 'messageignore_id=' . int($id) . " AND ignore_node=$_->{node_id}") ? 1 : 0,
            } } @{ $groups_of{$id} } ],
        };
    }

    return [$self->HTTP_OK, {
        success        => 1,
        inactive_users => [ sort { lc($a->{user_title}) cmp lc($b->{user_title}) } @away ],
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
