package Everything::Page::e2_penny_jar;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

=head1 NAME

Everything::Page::e2_penny_jar - E2 Penny Jar

=head1 DESCRIPTION

A community GP sharing feature. Users can give or take a penny (1 GP) from a shared jar.

=head1 METHODS

=head2 buildReactData($REQUEST)

Pure-render: returns how many pennies are in the jar. The member's GP and whether they opted out
of GP come from the user prop. The give/take
WRITE moved to POST /api/e2_penny_jar/give|take (Everything::API::e2_penny_jar, #4453,
Refs #4298), so this page no longer mutates off C<give>/C<take> query params.

=cut

sub buildReactData {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;
    my $APP = $self->APP;
    # Get penny jar setting (current jar count lives in the setting vars under key '1')
    my $pennynode = $DB->getNode('penny jar', 'setting');
    my $pennies = $APP->getVars($pennynode);
    my $pennies_count = $pennies->{1} || 0;

    return {
        type => 'e2_penny_jar',
        pennies_in_jar => $pennies_count
    };
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>

=cut
