use Object::Pad;

class Everything::API::your_gravatar :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::your_gravatar - the viewer's gravatar in every size and style

=head1 DESCRIPTION

  GET /api/your_gravatar

Members only. C<gravatars>: four sizes, each with the address of the picture in four styles.

=cut

sub routes { return { 'GET /' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my @gravatars;
    for my $size (16, 32, 64, 128) {
        push @gravatars, {
            size => $size,
            urls => [ map { { style => $_ || 'default', url => $user->gravatar_img_url($_, $size) } }
                (undef, 'identicon', 'monsterid', 'wavatar') ],
        };
    }
    return [$self->HTTP_OK, { success => 1, gravatars => \@gravatars }];
}

1;
