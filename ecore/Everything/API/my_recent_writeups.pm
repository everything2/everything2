package Everything::API::my_recent_writeups;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::my_recent_writeups - how much a member has published in the past year

=head1 DESCRIPTION

  GET /api/my_recent_writeups

Members only, their own C<writeup_count>. Maintenance nodes don't count.

=cut

sub routes { return { "/" => "show" }; }

sub show {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    my @not = grep { /\A\d+\z/ } @{ $self->CONF->maintenance_nodes || [] };
    my ($count) = $self->DB->{dbh}->selectrow_array(
        'SELECT COUNT(*) FROM node JOIN writeup ON writeup_id = node_id
            WHERE publishtime > (NOW() - INTERVAL 1 YEAR) AND author_user = ?'
        . (@not ? ' AND node_id NOT IN (' . join(',', @not) . ')' : ''),
        undef, $REQUEST->user->node_id);

    return [$self->HTTP_OK, { success => 1, writeup_count => int($count) }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
