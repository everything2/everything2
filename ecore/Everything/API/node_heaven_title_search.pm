package Everything::API::node_heaven_title_search;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::node_heaven_title_search - find deleted writeups by title

=head1 DESCRIPTION

  GET /api/node_heaven_title_search?heaventitle=<title>

Admin-only. Finds the writeups in Node Heaven whose title is "<title> (<type>)", newest first.
C<self_kill_count> is how many of them the viewer deleted.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Access denied. This tool is restricted to administrators.' }]
        unless $user->is_admin;

    my $search_title = $REQUEST->param('heaventitle') || '';
    $search_title =~ s/".*//;    # Strip anything after a quote
    $search_title =~ s/^\s+|\s+$//g;

    my @results;
    my $self_kill_count = 0;

    if ($search_title) {
        # A writeup's title is "Node Title (type)"
        my $csr = $DB->sqlSelectMany('*', 'heaven', 'title like ' . $DB->quote($search_title . ' (%'),
            'ORDER BY createtime DESC');

        while (my $row = $csr->fetchrow_hashref) {
            my $author = $DB->getNodeById($row->{author_user}, 'light');
            my $killa_title;
            if ($row->{killa_user} && $row->{killa_user} != -1) {
                my $killa = $DB->getNodeById($row->{killa_user}, 'light');
                $killa_title = $killa ? $killa->{title} : 'Unknown';
                $self_kill_count++ if $row->{killa_user} == $user->node_id;
            }

            push @results, {
                node_id      => int($row->{node_id}),
                title        => $row->{title},
                createtime   => $row->{createtime},
                reputation   => int($row->{reputation} || 0),
                author_user  => int($row->{author_user} || 0),
                author_title => $author ? $author->{title} : 'Unknown',
                killa_user   => int($row->{killa_user} || 0),
                killa_title  => $killa_title,
            };
        }
    }

    my $visit_node = $DB->getNode('Node Heaven Visitation', 'superdoc');

    return [$self->HTTP_OK, {
        success         => 1,
        search_title    => $search_title,
        results         => \@results,
        total_count     => scalar(@results),
        self_kill_count => $self_kill_count,
        visit_node_id   => $visit_node ? int($visit_node->{node_id}) : 0,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
