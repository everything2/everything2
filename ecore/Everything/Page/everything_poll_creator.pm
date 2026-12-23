package Everything::Page::everything_poll_creator;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

sub buildReactData {
    my ($self, $REQUEST) = @_;

    return { type => 'everything_poll_creator' };
}

__PACKAGE__->meta->make_immutable;

1;
