use Object::Pad;

class Everything::API::a_year_ago_today :isa(Everything::API);

use namespace::autoclean;
use Everything::Dates;

=head1 NAME

Everything::API::a_year_ago_today - what was written on this day in a past year

=head1 DESCRIPTION

  GET /api/a_year_ago_today?yearsago=<n>&startat=<n>

Public. Oldest first, 50 at a time, from C<startat>; C<yearsago> is 1 unless given.

=cut

sub routes { return { 'GET /' => 'list' }; }

sub list {
    my ($self, $REQUEST) = @_;

    # Digits only, and no more than MySQL takes
    my ($yearsago, $startat) = map {
        my $number = $REQUEST->param($_) // '';
        $number =~ s/[^0-9]//g;
        int(substr($number, 0, 9) || 0);
    } qw(yearsago startat);
    $yearsago ||= 1;

    my $previous = $self->_on_this_day($yearsago, $startat);

    return [$self->HTTP_OK, {
        success      => 1,
        current_year => (localtime)[5] + 1900,
        yearsago     => $yearsago,
        startat      => $startat,
        count        => $previous->{count},
        nodes        => $previous->{nodes},
    }];
}

sub _on_this_day {
    my ($self, $yearsago, $startat) = @_;
    my ($DB, @bind) = ($self->DB, $self->DB->getType('writeup')->{node_id}, $yearsago, $yearsago);
    my $where = 'type_nodetype = ? AND createtime > (CURDATE() - INTERVAL ? YEAR)
        AND createtime < ((CURDATE() - INTERVAL ? YEAR) + INTERVAL 1 DAY)';

    my $count = $DB->sqlSelect('COUNT(*)', 'node', $where, '', \@bind);
    my $ids   = $DB->getDatabaseHandle->selectcol_arrayref("SELECT node_id FROM node WHERE $where ORDER BY createtime LIMIT ?, 50", {}, @bind, $startat);
    return { count => int($count || 0), nodes => [ map { $self->_entry($_) } grep { $_ } map { $self->APP->node_by_id($_) } @$ids ] };
}

# What the page shows of one. Its e2node or author may be gone.
sub _entry {
    my ($self, $writeup) = @_;
    my ($parent, $author) = map { $_->is_null ? undef : { node_id => int($_->node_id), title => $_->title } } $writeup->parent, $writeup->author;
    return {
        node_id    => int($writeup->node_id),
        createtime => Everything::Dates->iso($writeup->createtime),
        parent     => $parent,
        author     => $author,
    };
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
