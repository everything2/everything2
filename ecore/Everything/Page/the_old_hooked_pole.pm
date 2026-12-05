package Everything::Page::the_old_hooked_pole;

use Moose;
extends 'Everything::Page';

=head1 Everything::Page::the_old_hooked_pole

React page for The Old Hooked Pole - admin tool for mass user account management.

This is now a thin read-only scaffold: it just confirms the viewer is an admin (the
page is a restricted_superdoc) and hands the React component what it needs to render
the form. All the actual work (the safety checks + delete/lock/smite) moved to the
admin-gated POST /api/admin/users/cleanup endpoint, which the component calls on submit.

=cut

sub buildReactData
{
    my ( $self, $REQUEST ) = @_;

    my $APP  = $self->APP;
    my $USER = $REQUEST->user;

    # Admin check: the page is a restricted_superdoc
    unless ( $APP->isAdmin( $USER->NODEDATA ) ) {
        return {
            type    => 'the_old_hooked_pole',
            message => "You've got other things to snoop on, don't ya."
        };
    }

    # prefill username, for links coming in from the spam-detection tools. Transport-agnostic
    # accessor ($REQUEST->param delegates to the Plack query object) so the pagestate API path
    # parses it identically. (routing-epoch param sweep, tranche T3a -- #4494.)
    my $prefill = scalar( $REQUEST->param('prefill') ) || '';

    return {
        type    => 'the_old_hooked_pole',
        prefill => $prefill,
    };
}

__PACKAGE__->meta->make_immutable;

1;

=head1 SEE ALSO

L<Everything::Page>

=cut
