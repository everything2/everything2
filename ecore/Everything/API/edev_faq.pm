package Everything::API::edev_faq;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::edev_faq - whether the reader of the EDev FAQ is in edev

=head1 DESCRIPTION

  GET /api/edev_faq

C<is_edev>: whether the viewer is a member of edev themselves. An admin has a developer's powers (and
C<e2.user.developer>) without being one. Public.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, {
        success => 1,
        is_edev => $self->APP->isDeveloper($REQUEST->user->NODEDATA, 'nogods') ? 1 : 0,
    }];
}

__PACKAGE__->meta->make_immutable;
1;
