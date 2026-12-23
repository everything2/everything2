package Everything::API::user_drafts;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::user_drafts - another member's drafts that the viewer may find

=head1 DESCRIPTION

  GET /api/user_drafts?other_user=<name>&offset=<n>

Members only. Lists the drafts of C<other_user> that C<canSeeDraft> lets the viewer find, newest
first, 20 at a time. For the viewer's own name or an unknown one there is no other member to show:
C<user> is null and the list is empty. A member's own drafts are at /api/drafts.

=cut

my $PAGE_SIZE = 20;

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $APP  = $self->APP;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my ($offset) = ($REQUEST->param('offset') || '') =~ /\A([0-9]{1,9})\z/;
    $offset = int($offset || 0);

    my $name  = $REQUEST->param('other_user');
    my $other = $name ? $DB->getNode($name, 'user') : undef;
    undef $other if $other && $other->{node_id} == $user->node_id;

    my @drafts;
    if ($other) {
        my $sth = $DB->{dbh}->prepare(q|
            SELECT node.node_id, node.title, node.createtime,
                   draft.publication_status, draft.collaborators,
                   ps.title AS status_title,
                   document.doctext
            FROM node
            JOIN draft ON draft.draft_id = node.node_id
            JOIN document ON document.document_id = node.node_id
            LEFT JOIN node AS ps ON ps.node_id = draft.publication_status
            WHERE node.author_user = ?
            AND node.type_nodetype = ?
            ORDER BY node.createtime DESC
        |);
        $sth->execute($other->{node_id}, $DB->getType('draft')->{node_id});

        while (my $row = $sth->fetchrow_hashref) {
            my $draft = {
                node_id            => $row->{node_id},
                author_user        => $other->{node_id},
                publication_status => $row->{publication_status},
                collaborators      => $row->{collaborators},
            };
            next unless $APP->canSeeDraft($user->NODEDATA, $draft, 'find');

            push @drafts, {
                node_id    => int($row->{node_id}),
                title      => $row->{title},
                createtime => $row->{createtime},
                status     => $row->{status_title} || 'unknown',
                doctext    => $row->{doctext} || '',
            };
        }
    }

    my $total = scalar @drafts;
    @drafts = $offset < $total ? splice(@drafts, $offset, $PAGE_SIZE) : ();

    return [$self->HTTP_OK, {
        success    => 1,
        user       => $other ? { node_id => int($other->{node_id}), title => $other->{title} } : undef,
        drafts     => \@drafts,
        pagination => {
            offset   => $offset,
            limit    => $PAGE_SIZE,
            total    => $total,
            has_more => $offset + $PAGE_SIZE < $total ? 1 : 0,
        },
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::drafts>

=cut
