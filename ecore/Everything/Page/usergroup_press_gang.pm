package Everything::Page::usergroup_press_gang;

use Moose;
extends 'Everything::Page';

=head1 NAME

Everything::Page::usergroup_press_gang - Bulk add users to a usergroup

=head1 DESCRIPTION

Admin tool for adding multiple users to a usergroup at once.
More convenient than adding them one at a time via the node bucket.

=cut

sub buildReactData {
    my ($self, $REQUEST) = @_;

    # The Simple Usergroup Editor, for admins only
    return {
        type  => 'simple_usergroup_editor',
        error => 'This page is restricted to administrators.'
    } unless $REQUEST->user->is_admin;

    return { type => 'simple_usergroup_editor' };
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>

=cut
