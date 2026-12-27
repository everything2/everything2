package Everything::API::ipfrom;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::ipfrom - the address the viewer is coming from

=head1 DESCRIPTION

  GET /api/ipfrom

C<ip>: the viewer's own address, as the site sees it.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    return [$self->HTTP_OK, { success => 1, ip => $REQUEST->get_ip }];
}

__PACKAGE__->meta->make_immutable;
1;
