use Object::Pad;

class Everything::Page::new_writeups_atom_feed :isa(Everything::Page);

use namespace::autoclean;
use Everything::AtomFeed;

sub mimetype { return 'application/atom+xml' }

=head1 NAME

Everything::Page::new_writeups_atom_feed - New Writeups Atom Feed

=head1 DESCRIPTION

Returns Atom feed for recent writeups, filtered by user preferences.

Query parameters:
- foruser: Generate user-specific feed

=head1 METHODS

=head2 display($REQUEST, $node)

Generates Atom feed for new writeups.

=cut

sub display {
    my ($self, $REQUEST, $node) = @_;
    my $name = $REQUEST->param('foruser');
    my $user = defined $name && length $name ? $self->APP->node_by_name($name, 'user') : undef;
    my $feed = $user && Everything::AtomFeed->by_user($user);

    # The list is cached, so a writeup on it may have been deleted or unpublished since (#4848)
    $feed ||= Everything::AtomFeed->xml(
        title   => 'Everything2 New Writeups',
        id      => 'https://everything2.com/?node=New%20Writeups%20Atom%20Feed',
        page    => 'https://everything2.com/node/superdoc/Writeups+by+Type',
        self    => 'https://everything2.com/node/ticker/New+Writeups+Atom+Feed',
        entries => [ grep { $_ && $_->type->title eq 'writeup' }
            map { $self->APP->node_by_id($_->{node_id}) } @{$REQUEST->user->new_writeups(25)} ],
    );

    return [$self->HTTP_OK, $feed, {type => $self->mimetype}];
}

1;

=head1 SEE ALSO

L<Everything::Page>

=cut
