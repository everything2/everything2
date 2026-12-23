package Everything::Page::the_oracle;

use Moose;
extends 'Everything::Page';

=head1 NAME

Everything::Page::the_oracle - User variable viewer/editor

=head1 DESCRIPTION

The Oracle allows admins to view and edit all user variables,
and Content Editors to view a limited subset of user variables. React reads the URL and gets the
variables from GET /api/oracle/vars, which decides who may see what.

This is the "modern" Oracle with enhanced formatting and CE access.
The Oracle Classic reuses this same Page class with classic_mode=1.

=cut

# classic_mode: 0 for The Oracle (friendly view, editors + admins); overridden to 1 by
# Everything::Page::the_oracle_classic (raw all-vars view, admins only). Both documents
# share this one implementation + the TheOracle React component -- they differ only by
# this flag and their title. (#4298)
sub classic_mode { return 0 }

sub buildReactData {
    my ($self, $REQUEST) = @_;
    return { type => 'the_oracle', classic_mode => $self->classic_mode };
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>, L<Everything::Page::the_oracle_classic>

=cut
