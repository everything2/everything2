use Object::Pad;

class Everything::API::the_node_crypt :isa(Everything::API);

use namespace::autoclean;
use Everything::Serialization qw(safe_deserialize_dumper);

=head1 NAME

Everything::API::the_node_crypt - deleted nodes in the tomb

=head1 DESCRIPTION

  GET /api/the_node_crypt?startat=<how many to skip>&find=<part of a title>
  GET /api/the_node_crypt?opencoffin=<node id>

Admin-only. Lists what's in the tomb, C<page_size> nodes at a time from the newest node on, with C<count>, how many
there are in all. C<find> keeps the ones with that in their title. With C<opencoffin> it shows one deleted node: its
fields, without credentials, and C<resurrect_refusal> when it can't be brought back.

=cut

my $PAGE_SIZE = 100;

sub routes { return { 'GET /' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'This page is restricted to administrators.' }]
        unless $REQUEST->user->is_admin;

    my $coffin_id = $REQUEST->param('opencoffin');
    return [$self->HTTP_OK, $coffin_id ? $self->_view_coffin($coffin_id)
        : $self->_list_tomb(scalar($REQUEST->param('find')), $REQUEST->int_param('startat', 0))];
}

sub _view_coffin {
    my ($self, $coffin_id) = @_;
    my $DB = $self->DB;

    my $dbh = $DB->getDatabaseHandle();
    my $N = $DB->sqlSelectHashref('*', 'tomb', 'node_id=' . $dbh->quote($coffin_id));

    unless ($N) {
        return { success => 0, error => "Node $coffin_id not found in tomb" };
    }

    # Why it can't be resurrected, if it can't: shown in place of the RESURRECT link.
    my $refusal = $DB->resurrect_refusal($coffin_id, 'tomb');

    # Deserialize the stored data. A row with no copy, or one that can't be read, still shows its tomb columns.
    my $stored = length($N->{data} // '') ? safe_deserialize_dumper('my ' . $N->{data}) : undef;
    $stored = {} unless ref($stored) eq 'HASH';

    # Merge data into main hash
    @$N{keys %$stored} = values %$stored;
    delete $N->{data};

    # Credentials and the old _ORIGINAL_VALUES snapshot aren't shown, even from an older copy that has them.
    delete @$N{ $DB->tomb_never_stores($N->{type_nodetype}) };

    # Check if already resurrected
    my $existing = $DB->getNodeById($coffin_id);
    my $is_resurrected = $existing ? 1 : 0;
    my $existing_title = $existing ? $existing->{title} : undef;

    # Get dr. nate's secret lab for resurrection link
    my $lab = $DB->getNode("dr. nate's secret lab", 'restricted_superdoc');
    my $lab_id = $lab ? int($lab->{node_id}) : undef;

    # Build fields list, resolving node IDs to titles where appropriate
    my @fields = ();
    foreach my $key (sort keys %$N) {
        my $value = $N->{$key};
        my $is_node_id = 0;
        my $resolved_title = undef;

        # Fields ending in _ that have numeric values might be node IDs
        if ($key =~ /_/ && defined($value) && $value =~ /^\d+$/ && $value != -1) {
            my $ref_node = $DB->getNodeById($value);
            if ($ref_node) {
                $is_node_id = 1;
                $resolved_title = $ref_node->{title};
            }
        }

        push @fields, {
            key            => $key,
            value          => defined($value) ? "$value" : '',
            is_node_id     => $is_node_id,
            resolved_title => $resolved_title
        };
    }

    return {
        success         => 1,
        viewing_coffin  => 1,
        coffin_id       => int($coffin_id),
        is_resurrected  => $is_resurrected,
        existing_title  => $existing_title,
        lab_id          => $lab_id,
        resurrect_refusal => $refusal,
        fields          => \@fields,
        field_count     => scalar(@fields)
    };
}

sub _list_tomb {
    my ($self, $find, $startat) = @_;
    my $dbh = $self->DB->getDatabaseHandle();
    $startat = 0 if $startat < 0;

    # % and _ in what's looked for are only themselves
    my $like = '%' . (($find // '') =~ s/([\\%_])/\\$1/gr) . '%';
    my ($count) = $dbh->selectrow_array(q{SELECT COUNT(*) FROM tomb WHERE COALESCE(title, '') LIKE ?}, {}, $like);
    my $rows = $dbh->selectall_arrayref(q{
        SELECT tomb.title, tomb.type_nodetype, tomb.author_user, tomb.killa_user, tomb.node_id,
            type.title AS type_title, author.title AS author_title, killa.title AS killa_title
        FROM tomb LEFT JOIN node type ON type.node_id = tomb.type_nodetype
            LEFT JOIN node author ON author.node_id = tomb.author_user
            LEFT JOIN node killa ON killa.node_id = tomb.killa_user
        WHERE COALESCE(tomb.title, '') LIKE ? ORDER BY tomb.node_id DESC LIMIT ?, ?}, { Slice => {} }, $like, int($startat), $PAGE_SIZE);

    my @items = ();
    foreach my $N (@$rows) {
        my $killa = $N->{killa_user};
        $killa = 0 if $killa == -1;
        my $author_id = $N->{author_user};

        push @items, {
            node_id       => int($N->{node_id}),
            title         => $N->{title},
            type_id       => int($N->{type_nodetype}),
            type_title    => $N->{type_title} // 'unknown',
            author_id     => $author_id == -1 ? undef : int($author_id),
            author_title  => $N->{author_title},
            killa_id      => $killa ? int($killa) : undef,
            killa_title   => $N->{killa_title}
        };
    }

    return {
        success   => 1,
        items     => \@items,
        count     => int($count),
        startat   => int($startat),
        page_size => $PAGE_SIZE,
    };
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
