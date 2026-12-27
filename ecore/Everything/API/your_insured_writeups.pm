package Everything::API::your_insured_writeups;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::your_insured_writeups - what an editor insured that is still insured

=head1 DESCRIPTION

  GET /api/your_insured_writeups

Editors only: the asking editor's own, as C<{ node_id, title, type }>.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Editors only' }] unless $REQUEST->user->is_editor;

    my $insured = $DB->getNode('insured', 'publication_status');
    my $ids = $insured ? $DB->{dbh}->selectcol_arrayref(
        'SELECT publish_id FROM publish JOIN draft ON draft_id = publish_id WHERE publisher = ? AND publication_status = ?',
        undef, $REQUEST->user->id, $insured->{node_id}) : [];

    return [$self->HTTP_OK, {
        success  => 1,
        writeups => [ map { $_->json_reference } grep { $_ } map { $self->APP->node_by_id($_) } @$ids ],
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
