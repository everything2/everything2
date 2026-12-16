package Everything::Page::my_achievements;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

use Everything::Achievements;

=head1 Everything::Page::my_achievements

React page for My Achievements: the member's earned and available achievements. Opening
the page also checks for new ones; the React page does that through
POST /api/achievements/check, so this page only reads.

=cut

sub buildReactData
{
    my ( $self, $REQUEST ) = @_;
    my $USER = $REQUEST->user;

    return {
        type => 'my_achievements',
        %{ Everything::Achievements->list( $self->APP, $USER->node_id ) },
    };
}

__PACKAGE__->meta->make_immutable;

1;

=head1 SEE ALSO

L<Everything::Page>, L<Everything::Achievements>, L<Everything::API::achievements>

=cut
