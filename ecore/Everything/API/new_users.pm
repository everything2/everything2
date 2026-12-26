package Everything::API::new_users;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::new_users - accounts made in the past week

=head1 DESCRIPTION

  GET /api/new_users?start=<n>
  GET /api/new_users?locked=1&start=<n>

Editors only: Fresh Blood, and with C<locked> Freshly Bloodied, the ones since locked and who by.
Newest first, 50 at a time, from C<start>. The counts are of the whole week.

=cut

my $PAGE_SIZE = 50;

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $dbh = $self->DB->{dbh};

    return [$self->HTTP_OK, { success => 0, error => 'Editors only' }] unless $REQUEST->user->is_editor;

    my $locked = $REQUEST->param('locked');
    my $start  = $REQUEST->int_param('start', 0);
    $start = 0 if $start < 0;

    my $this_week = 'node.createtime > DATE_SUB(NOW(), INTERVAL 1 WEEK)';
    my ($total, $logged_in, $locked_count) = $dbh->selectrow_array(
        "SELECT COUNT(*), SUM(lasttime > 0), SUM(acctlock != 0) FROM user JOIN node ON node_id = user_id WHERE $this_week");

    my ($columns, $join) = $locked
        ? (', locker.node_id AS locker_id, locker.title AS locker_name', 'JOIN node locker ON locker.node_id = user.acctlock')
        : ('', '');
    my $rows = $dbh->selectall_arrayref(qq{
        SELECT user_id, user.nick, node.title, node.createtime, IF(lasttime > 0, lasttime, NULL) AS lasttime, validemail,
            (SELECT notetext FROM nodenote WHERE nodenote_nodeid = user_id LIMIT 1) AS notetext $columns
        FROM user JOIN node ON node.node_id = user_id $join
        WHERE $this_week
        ORDER BY node.createtime DESC, user_id DESC
        LIMIT $start, $PAGE_SIZE
    }, { Slice => {} });

    foreach my $row (@$rows) {
        $row->{$_} = int($row->{$_} || 0) for qw(user_id validemail), $locked ? 'locker_id' : ();
        $row->{notetext} //= '';
    }

    return [$self->HTTP_OK, {
        success         => 1,
        total_users     => int($total || 0),
        logged_in_count => int($logged_in || 0),
        locked_count    => int($locked_count || 0),
        users           => $rows,
        start           => 0 + $start,
        page_size       => $PAGE_SIZE,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
