package Everything::API::list_html_tags;

use Moose;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::list_html_tags - the HTML a writeup may use

=head1 DESCRIPTION

  GET /api/list_html_tags

Public. C<approvedTags>: each approved tag, with its attributes separated by commas, or C<1> for none.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    return [$self->HTTP_OK, {
        success      => 1,
        approvedTags => $self->APP->node_by_name('approved html tags', 'setting')->VARS,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
