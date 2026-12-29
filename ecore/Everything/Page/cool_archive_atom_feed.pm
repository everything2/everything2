use Object::Pad;

class Everything::Page::cool_archive_atom_feed :isa(Everything::Page);

use namespace::autoclean;
use Everything::AtomFeed;

sub mimetype { return 'application/atom+xml' }

=head1 NAME

Everything::Page::cool_archive_atom_feed - Cool Archive Atom Feed

=head1 DESCRIPTION

Returns Atom feed for cool writeups with various sorting/filtering options.

Query parameters:
- foruser: Generate user-specific feed
- cooluser: Filter by user who cooled or wrote
- useraction: 'cooled' or 'written'
- orderby: Sort order (tstamp DESC, reputation DESC, etc.)

=head1 METHODS

=cut

my %ORDER = map { $_ => 1 } ('cooled DESC', 'tstamp DESC', 'tstamp ASC', 'title ASC', 'title DESC', 'reputation DESC', 'reputation ASC');

=head2 display($REQUEST, $node)

Generates Atom feed for cool archive.

=cut

sub display {
    my ($self, $REQUEST, $node) = @_;
    my ($APP, $DB) = ($self->APP, $self->DB);
    my ($name, $cooler, $action, $order) = map { $REQUEST->param($_) // '' } qw(foruser cooluser useraction orderby);

    my $user = length $name ? $APP->node_by_name($name, 'user') : undef;
    my $own  = $user && Everything::AtomFeed->by_user($user);
    return [$self->HTTP_OK, $own, {type => $self->mimetype}] if $own;

    $order = 'tstamp DESC' unless $ORDER{$order};

    my $where = 'node_id=coolwriteups_id and coolwriteups_id=writeup_id and cooled != 0';
    my $note;
    if ($cooler) {
        my $who = $APP->node_by_name($cooler, 'user');
        $note = "Sorry, no '$cooler' is found on the system!" unless $who;
        $where .= ' AND cooledby_user=' . $who->node_id if $who && $action eq 'cooled';
        $where .= ' AND author_user=' . $who->node_id   if $who && $action eq 'written';
    } elsif ($order !~ /\Atstamp /) {
        $note = 'To sort by title, reputation, or number of C!s, a user name must be supplied.';
    }

    my $ids = $note ? [] : $DB->getDatabaseHandle->selectcol_arrayref(
        "SELECT node_id FROM coolwriteups, node, writeup WHERE $where ORDER BY $order LIMIT 25") || [];

    return [$self->HTTP_OK, Everything::AtomFeed->xml(
        title   => 'Everything2 Cool Archive',
        id      => 'http://everything2.com/?node=Cool%20Archive%20Atom%20Feed',
        page    => 'https://everything2.com/?node=Cool%20Archive',
        self    => 'https://everything2.com/node/ticker/Cool+Archive+Atom+Feed',
        note    => $note,
        entries => [ grep { $_ && $_->type->title eq 'writeup' } map { $APP->node_by_id($_) } @$ids ],
    ), {type => $self->mimetype}];
}

1;

=head1 SEE ALSO

L<Everything::Page>

=cut
