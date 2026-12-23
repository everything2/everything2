package Everything::API::who_is_doing_what;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::who_is_doing_what - recently created nodes, except the everyday kinds

=head1 DESCRIPTION

  GET /api/who_is_doing_what?days=<1 to 30>

Admin-only: the page's node is an oppressor_superdoc, but it has always turned editors away itself.
Leaves out writeups, e2nodes, drafts, users and debate comments; the newest 500 at most.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Admins only' }] unless $REQUEST->user->is_admin;

    my ($days) = ($REQUEST->param('days') || '') =~ /\A\s*([0-9]{1,6})/;
    $days = int($days || 2);
    $days = 30 if $days > 30;

    my $ignore = join ',', map { $_->{node_id} } grep { $_ }
        map { $DB->getType($_) } qw(writeup e2node draft user debatecomment);

    my $csr = $DB->sqlSelectMany(
        'node_id, title, type_nodetype, author_user, createtime', 'node',
        "createtime >= DATE_SUB(NOW(), INTERVAL $days DAY) AND type_nodetype NOT IN ($ignore)",
        'ORDER BY createtime DESC LIMIT 500'
    );

    my @nodes;
    while (my $row = $csr->fetchrow_hashref) {
        my $type   = $DB->getNodeById($row->{type_nodetype});
        my $author = $DB->getNodeById($row->{author_user});
        push @nodes, {
            node_id    => int($row->{node_id}),
            title      => $row->{title},
            type       => $type ? $type->{title} : 'unknown',
            author_id  => int($row->{author_user}),
            author     => $author ? $author->{title} : 'unknown',
            createtime => $row->{createtime},
        };
    }

    return [$self->HTTP_OK, { success => 1, nodes => \@nodes, days => 0 + $days, node_count => scalar(@nodes) }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
