package Everything::API::trajectory;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 Everything::API::trajectory

API for Site Trajectory - historical site statistics by month.

=cut

sub routes
{
    return {
        "get_data" => "get_data"
    };
}

=head2 get_data

Get site trajectory data (monthly writeups, users, cools).

GET /api/trajectory/get_data?back_to_year=2020

Returns monthly statistics from specified year to present. Members only: guests get
success 0 and an error.

=cut

sub get_data
{
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user->NODEDATA;
    my $APP = $self->APP;

    # Block guest users
    if ($APP->isGuest($USER)) {
        return [$self->HTTP_OK, {
            success => 0,
            error => 'You must be logged in to view site trajectory data.'
        }];
    }

    my (undef, undef, undef, undef, $month, $year) = gmtime(time);
    $year += 1900;

    # From 1999 (when E2 started) to this year; 5 years back unless asked otherwise
    my $back_to_year = $REQUEST->param("back_to_year") // '';
    $back_to_year = $year - 5 unless $back_to_year =~ /\A[1-9]\d{0,8}\z/;
    $back_to_year = 1999 if $back_to_year < 1999;
    $back_to_year = $year if $back_to_year > $year;

    # Newest month first, starting with the current one
    my @data;
    for my $y (reverse($back_to_year .. $year)) {
        my $counts = $self->_year_counts($y, $year);
        for my $m (reverse(1 .. ($y == $year ? $month + 1 : 12))) {
            my ($writeups, $users, $cools) = map { int($counts->{$_}{$m} || 0) } qw(writeups users cools);
            push @data, {
                year => int($y),
                month => int($m),
                writeup_count => $writeups,
                user_count => $users,
                cool_count => $cools,
                cnw_ratio => sprintf("%.2f", $writeups > 0 ? $cools / $writeups : 0)
            };
        }
    }

    return [$self->HTTP_OK, {
        success => 1,
        data => \@data,
        current_year => int($year),
        back_to_year => int($back_to_year)
    }];
}

# One year's counts by month: { writeups => { 1 => n, ... }, users => {...}, cools => {...} }.
# Each worker remembers them: finished years barely change (a day), the current one does
# (10 minutes).
my %year_cache;

sub _year_counts
{
    my ($self, $y, $current_year) = @_;

    my $cached = $year_cache{$y};
    return $cached->{counts} if $cached && $cached->{expires} > time;

    my $writeup_type_id = int($self->DB->getType('writeup')->{node_id});
    my $within = sub {
        my ($column) = @_;
        return "$column >= '$y-01-01' AND $column < '" . ($y + 1) . "-01-01'";
    };

    my $counts = {
        writeups => scalar $self->_by_month('publishtime', 'COUNT(*)',
            'node JOIN writeup ON writeup.writeup_id=node.node_id',
            "type_nodetype=$writeup_type_id AND " . $within->('publishtime')),
        # Contributing users: distinct authors of the month's writeups
        users => scalar $self->_by_month('createtime', 'COUNT(DISTINCT author_user)',
            'node', "type_nodetype=$writeup_type_id AND " . $within->('createtime')),
        cools => scalar $self->_by_month('tstamp', 'COUNT(*)', 'coolwriteups', $within->('tstamp')),
    };

    # A failed query is shown as zeros this once, not remembered
    if (!grep { !defined } values %$counts) {
        $year_cache{$y} = { counts => $counts, expires => time + ($y < $current_year ? 86400 : 600) };
    }
    return $counts;
}

sub _by_month
{
    my ($self, $column, $count, $from, $where) = @_;

    my $csr = $self->DB->sqlSelectMany("MONTH($column), $count", $from, $where, "GROUP BY MONTH($column)");
    return unless $csr;
    return { map { $_->[0] => $_->[1] } @{ $csr->fetchall_arrayref } };
}

__PACKAGE__->meta->make_immutable;

1;
