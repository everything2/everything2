package Everything::Page::decloaker;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

sub buildReactData {
    my ( $self, $REQUEST ) = @_;

    my $APP  = $REQUEST->APP;
    my $user = $REQUEST->user;

    # React component will call /api/chatroom/set_cloaked to uncloak
    # and update global state
    # Anyone signed in can uncloak; only members who can cloak get "Back into the shadows".
    return {
        success   => 1,
        can_cloak => $APP->userCanCloak( $user->NODEDATA ) ? 1 : 0,
        message   => 'Uncloaking...'
    };
}

__PACKAGE__->meta->make_immutable;

1;
