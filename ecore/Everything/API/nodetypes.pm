package Everything::API::nodetypes;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::nodetypes - every nodetype, for the tools that ask an admin to pick one

=head1 DESCRIPTION

  GET /api/nodetypes

Admins only: Create Node and Nodetype Changer. By title, with C<permanent_cache> set on the types every
worker keeps in memory (Nodetype Changer warns about those).

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'This page is restricted to administrators.' }]
        unless $REQUEST->user->is_admin;

    my $permanent = $self->CONF->permanent_cache;
    my @types = map { {
        node_id         => int($_->{node_id}),
        title           => $_->{title},
        permanent_cache => exists $permanent->{ $_->{title} } ? 1 : 0,
    } } sort { lc($a->{title}) cmp lc($b->{title}) }
        $self->DB->getNodeWhere({ type_nodetype => $self->DB->getType('nodetype')->{node_id} });

    return [$self->HTTP_OK, { success => 1, nodetypes => \@types }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::nodetype_changer>, L<Everything::PureGates>

=cut
