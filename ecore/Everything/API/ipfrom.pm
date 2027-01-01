use Object::Pad;

class Everything::API::ipfrom :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::ipfrom - the address the viewer is coming from

=head1 DESCRIPTION

  GET /api/ipfrom

C<ip>: the viewer's own address, as the site sees it.

=cut

sub routes { return { 'GET /' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    return [$self->HTTP_OK, { success => 1, ip => $REQUEST->get_ip }];
}

1;
