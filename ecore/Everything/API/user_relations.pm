package Everything::API::user_relations;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::user_relations - who is in e2contact and chanops, and who leads them

=head1 DESCRIPTION

  GET /api/user_relations

Editors only, for the page about them. A group or person who no longer exists is null, and a group with
nobody in it has an empty list.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Editors only' }] unless $REQUEST->user->is_editor;

    my $reference = sub { my ($node) = @_; return $node && { node_id => int($node->{node_id}), title => $node->{title} } };
    my %answer = (
        leader   => $reference->($DB->getNode('mauler', 'user')) || undef,
        director => $reference->($DB->getNode('Tem42', 'user')) || undef,
    );
    foreach my $name (qw(e2contact chanops)) {
        my $group = $DB->getNode($name, 'usergroup');
        $answer{"${name}_node_id"} = $group ? int($group->{node_id}) : undef;
        $answer{"${name}_members"} = [ grep { $_ } map { $reference->($DB->getNodeById($_)) } @{ ($group && $group->{group}) || [] } ];
    }

    return [$self->HTTP_OK, { success => 1, %answer }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
