package Everything::Page::wheel_of_surprise;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

sub buildReactData {
    my ( $self, $REQUEST ) = @_;

    my $USER = $REQUEST->user;

    # Get user's GP and opt-out status
    # Note: $USER is a blessed user object, must call methods not hash access
    my $userGP        = $USER->GP || 0;
    my $hasGPOptout   = $USER->gp_optout ? 1 : 0;

    # Check if it's Halloween
    my $isHalloween = 0;    # TODO: Use $self->APP->isSpecialDate('halloween')

    # Type is automatically added by Application.pm
    return {
        result       => undef,    # No initial result
        isHalloween  => $isHalloween,
        userGP       => $userGP,
        hasGPOptout  => $hasGPOptout
    };
}

__PACKAGE__->meta->make_immutable;

1;
