package Everything::API::e2_sperm_counter;

use Moose;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::e2_sperm_counter - a very unscientific estimate

=head1 DESCRIPTION

  GET /api/e2_sperm_counter

Public. Two big numbers: one for everyone with an account, one for everyone here now.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    # 85% of us, at 1.2 to 1.4 billion each
    my $estimate = sub { my ($people) = @_; return int(sprintf('%.0f', $people * 0.85 * (rand(200_000_000) + 1_200_000_000))); };

    return [$self->HTTP_OK, {
        success      => 1,
        total_sperm  => $estimate->($DB->sqlSelect('COUNT(*)', 'user')),
        online_sperm => $estimate->($DB->sqlSelect('COUNT(*)', 'room')),
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
