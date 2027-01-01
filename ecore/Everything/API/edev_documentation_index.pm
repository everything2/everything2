use Object::Pad;

class Everything::API::edev_documentation_index :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::edev_documentation_index - index of edevdoc nodes

=head1 DESCRIPTION

Lists every C<edevdoc>, plus whether the caller is an edev developer (React uses that for the
create-new affordance; creation itself is a separate endpoint). Moved out of
C<Everything::Page::edev_documentation_index>'s buildReactData (#4557): the Page is a pure gate.
Public listing (superdoc) -- the index itself was never gated.

  GET /api/edev_documentation_index

=cut

sub routes { return { 'GET /' => 'list' }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    my @docs = map { { node_id => int($_->{node_id}), title => $_->{title} } }
        $DB->getNodeWhere({}, 'edevdoc', 'title');

    # Whether to show the create box. Admins can create edevdocs too, so it's the role, not membership.
    my $is_developer = $user->has_role('developer') ? \1 : \0;

    return [$self->HTTP_OK, {
        success      => 1,
        docs         => \@docs,
        is_developer => $is_developer,
    }];
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
