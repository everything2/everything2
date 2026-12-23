package Everything::Page::go_outside;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

=head1 Everything::Page::go_outside

React page for Go Outside - moves user to "outside" room (room 0).

=cut

sub buildReactData
{
    my ( $self, $REQUEST ) = @_;

    my $APP   = $self->APP;
    my $USER  = $REQUEST->user;
    my $VARS  = $APP->getVars( $USER->NODEDATA );

    # Check if user is locked in
    my $is_cool_person = $APP->isEditor( $USER->NODEDATA ) || $APP->isChanop( $USER->NODEDATA );
    my $locked_in = $VARS->{lockedin} || 0;

    if ( $locked_in > time && !$is_cool_person ) {
        my $remaining_time = int( ( $locked_in - time ) / 60 + 0.5 );
        return {
            type           => 'go_outside',
            success        => 0,
            locked_in      => 1,
            remaining_time => $remaining_time
        };
    }

    # Move user outside
    $APP->changeRoom( $USER->NODEDATA, 0 );

    return {
        type    => 'go_outside',
        success => 1
    };
}

__PACKAGE__->meta->make_immutable;

1;

=head1 SEE ALSO

L<Everything::Page>

=cut
