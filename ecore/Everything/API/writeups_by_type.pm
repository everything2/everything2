use Object::Pad;

class Everything::API::writeups_by_type :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::writeups_by_type - paginated writeups filtered by writeup type

=head1 DESCRIPTION

Public browse: a page of writeups, optionally filtered by writeup type, newest first. This used to
run inside C<Everything::Page::writeups_by_type>'s buildReactData off the ?wutype/count/page query
params; the params + the query now live here (#4524), the Page is a pure gate, and React
(WriteupsByType) reads the filters off the URL and calls this.

  GET /api/writeups_by_type?wutype=<id>&count=<n>&page=<n>

Ships data only (writeups + the type-filter options + the validated filter state); the static
per-page count choices and the empty-state copy are React's concern.

=cut

sub routes { return { 'GET /' => 'list' }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    my $count  = abs($REQUEST->int_param('count', 50));
    my $page   = abs($REQUEST->int_param('page', 0));
    $count = 50 if $count < 10 || $count > 500;   # sanity clamp (bounds the LIMIT)

    # Writeup types for the filter dropdown.
    my $writeuptype_type = $DB->getType('writeuptype');
    my @writeup_types = $DB->getNodeWhere({ type_nodetype => $writeuptype_type->{node_id} });
    my @type_options = ({ value => 0, label => 'All' });
    for my $wt (sort { $a->{title} cmp $b->{title} } @writeup_types) {
        push @type_options, { value => int($wt->{node_id}), label => $wt->{title} };
    }

    # The chosen type, if it's one of them
    my $wuType = abs($REQUEST->int_param('wutype', 0));
    my ($chosen) = grep { $_->{value} == $wuType } @type_options;
    $wuType = 0 unless $chosen;

    # Find the page's writeups in the index first, then look up only those. Joining before the limit read
    # every writeup up to the page asked for. All three values are integers.
    my $where  = $wuType ? "WHERE wrtype_writeuptype = $wuType" : '';
    my $offset = $page * $count;
    my $sth = $DB->sqlSelectMany(
        'node.node_id, writeup_id, parent_e2node, publishtime, node.author_user, node.title, type.title AS type_title',
        "(SELECT writeup_id FROM writeup $where ORDER BY publishtime DESC, writeup_id DESC LIMIT $offset, $count) page
            JOIN writeup USING (writeup_id) JOIN node ON writeup_id = node.node_id
            LEFT JOIN node type ON type.node_id = writeup.wrtype_writeuptype",
        '',
        'ORDER BY publishtime DESC, writeup_id DESC'
    );

    my @writeups;
    while (my $row = $sth->fetchrow_hashref) {
        my $author = $DB->getNodeById($row->{author_user});
        my $parent = $row->{parent_e2node} ? $DB->getNodeById($row->{parent_e2node}) : undef;
        push @writeups, {
            node_id      => int($row->{node_id}),
            title        => $row->{title},
            writeup_type => $row->{type_title} // '',
            publishtime  => $row->{publishtime},
            author => $author ? { node_id => int($author->{node_id}), title => $author->{title} } : undef,
            parent => $parent ? { node_id => int($parent->{node_id}), title => $parent->{title} } : undef,
        };
    }
    $sth->finish;

    return [$self->HTTP_OK, {
        success           => 1,
        writeups          => \@writeups,
        type_options      => \@type_options,
        current_type      => $wuType + 0,
        current_type_name => $chosen ? $chosen->{label} : 'All',
        current_count     => $count + 0,
        current_page      => $page + 0,
    }];
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
