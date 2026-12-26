package Everything::API::log_archive;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::log_archive - a month's day logs, dream logs, editor logs and root logs

=head1 DESCRIPTION

  GET /api/log_archive?m=<1 to 12>&y=<year>

Public. This month unless given; a month or year out of range counts as not given. Logs are found
by their e2node's title, oldest first.

=cut

my $MIN_YEAR = 1997;
my @MONTHS   = qw(January February March April May June July August September October November December);

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;

    my ($this_month, $max_year) = (gmtime)[4, 5];
    $max_year += 1900;

    my $month = $REQUEST->int_param('m', 0);
    $month = $this_month + 1 if $month < 1 || $month > 12;
    my $year = $REQUEST->int_param('y', 0);
    $year = $max_year if $year < $MIN_YEAR || $year > $max_year;

    my $name = $MONTHS[$month - 1];
    my $sth  = $self->DB->{dbh}->prepare(q{
        SELECT n.node_id AS writeup_id, n.title AS writeup_title,
            n.author_user AS author_id, author.title AS author_title,
            writeuptype.title AS writeup_type,
            e2node.node_id AS parent_id, e2node.title AS parent_title, n.createtime
        FROM node n
        JOIN writeup ON n.node_id = writeup.writeup_id
        JOIN node author ON n.author_user = author.node_id
        JOIN node writeuptype ON writeuptype.node_id = writeup.wrtype_writeuptype
        JOIN node e2node ON e2node.node_id = writeup.parent_e2node
        WHERE e2node.title LIKE ? OR e2node.title LIKE ? OR e2node.title = ? OR e2node.title = ?
        ORDER BY n.createtime
    });
    $sth->execute("$name %, $year", "Dream Log: $name %, $year", "Editor Log: $name $year", "root log: $name $year");

    my %logs = map { $_ => [] } qw(day_logs dream_logs editor_logs root_logs);
    while (my $row = $sth->fetchrow_hashref) {
        my $title = $row->{parent_title};
        my $kind = $title =~ /\A$name [0-9]{1,2}, [0-9]{4}\z/ ? 'day_logs'
            : $title =~ /\ADream Log: /  ? 'dream_logs'
            : $title =~ /\AEditor Log: / ? 'editor_logs'
            : $title =~ /\Aroot log: /   ? 'root_logs'
            :                              next;
        $row->{$_} = int($row->{$_}) for qw(writeup_id author_id parent_id);
        push @{ $logs{$kind} }, $row;
    }

    return [$self->HTTP_OK, {
        success  => 1,
        month    => $month,
        year     => $year,
        min_year => $MIN_YEAR,
        max_year => $max_year,
        %logs,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
