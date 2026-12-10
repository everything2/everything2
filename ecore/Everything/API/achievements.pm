package Everything::API::achievements;

use Moose;
extends 'Everything::API';

use Everything::Achievements;

=head1 Everything::API::achievements

=head2 POST /api/achievements/check

Checks every achievement for the signed-in member, awards any they now qualify for, and
returns their achievement list (the same shape as the My Achievements page) plus
C<awarded>, the ids newly earned. The My Achievements page calls this when it opens.

=cut

sub routes
{
    return { 'check' => 'check' };
}

sub check
{
    my ( $self, $REQUEST ) = @_;
    my $user = $REQUEST->user;

    return [ $self->HTTP_OK, { success => 0, error => 'Use POST' } ]
      unless uc( $REQUEST->request_method // '' ) eq 'POST';
    return [ $self->HTTP_OK, { success => 0, error => 'You must be signed in to check your achievements' } ]
      if $user->is_guest;

    my $awarded = $self->APP->check_achievements( $user->node_id );

    return [
        $self->HTTP_OK,
        {
            success => 1,
            awarded => [ map { int } @$awarded ],
            %{ Everything::Achievements->list( $self->APP, $user->node_id ) },
        }
    ];
}

__PACKAGE__->meta->make_immutable;

1;
