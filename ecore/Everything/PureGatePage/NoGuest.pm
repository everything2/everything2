package Everything::PureGatePage::NoGuest;

use Moose;
extends 'Everything::PureGatePage';
with 'Everything::Security::NoGuest';

=head1 NAME

Everything::PureGatePage::NoGuest - a pure-gate page that needs a signed-in member

=head1 DESCRIPTION

The members-only form of L<Everything::PureGatePage>, for the pages listed in
L<Everything::PureGates/no_guest>. A guest is sent to the login page and brought back after signing
in (#4895).

=cut

__PACKAGE__->meta->make_immutable;
1;
