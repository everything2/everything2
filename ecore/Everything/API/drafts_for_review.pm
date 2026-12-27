package Everything::API::drafts_for_review;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::drafts_for_review - drafts whose authors have asked for a review

=head1 DESCRIPTION

  GET /api/drafts_for_review

Members only, longest waiting first. Editors also get how many notes each has had since it was put up
(C<notecount>) and the last of them (C<latestnote>), and see the ones with none first.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my $review = $DB->getNode('review', 'publication_status')
        or return [$self->HTTP_OK, { success => 0, error => 'Review publication status not found' }];

    # Asking for a review leaves a note by nobody (noter_user 0): the last of those is when it was asked
    my $since = 'nodenote AS response WHERE response.nodenote_nodeid = request.nodenote_nodeid AND response.timestamp > request.timestamp';
    my ($notes, $order) = $user->is_editor
        ? (", (SELECT CONCAT(timestamp, ': ', notetext) FROM $since ORDER BY response.timestamp DESC LIMIT 1) AS latestnote,
              (SELECT COUNT(*) FROM $since) AS notecount", 'notecount > 0, request.timestamp')
        : ('', 'request.timestamp');
    my $rows = $DB->{dbh}->selectall_arrayref(qq{
        SELECT title, author_user, request.timestamp AS publishtime $notes
        FROM draft
        JOIN node ON node_id = draft_id
        JOIN nodenote AS request ON draft_id = request.nodenote_nodeid AND request.noter_user = 0
        LEFT JOIN nodenote AS newer ON request.nodenote_nodeid = newer.nodenote_nodeid
            AND newer.noter_user = 0 AND request.timestamp < newer.timestamp
        WHERE publication_status = ? AND newer.timestamp IS NULL
        ORDER BY $order
    }, { Slice => {} }, $review->{node_id});

    my @drafts;
    foreach my $row (@$rows) {
        my $author = $DB->getNodeById($row->{author_user});
        push @drafts, {
            title       => $row->{title},
            author      => $author ? $author->{title} : 'unknown',
            author_id   => int($row->{author_user}),
            publishtime => $row->{publishtime},
            $user->is_editor ? (
                notecount  => int($row->{notecount} || 0),
                latestnote => ($row->{latestnote} || '') =~ s/\[user\]//gr,
            ) : (),
        };
    }

    return [$self->HTTP_OK, { success => 1, drafts => \@drafts }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::drafts>, L<Everything::PureGates>

=cut
