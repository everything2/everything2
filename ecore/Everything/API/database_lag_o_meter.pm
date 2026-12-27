package Everything::API::database_lag_o_meter;

use Moose;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::database_lag_o_meter - how busy the database has been

=head1 DESCRIPTION

  GET /api/database_lag_o_meter

Public. The database's uptime, and how many of its queries were slow.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $dbh = $self->DB->{dbh};

    my %stats = map { @$_ } @{ $dbh->selectall_arrayref(q{SHOW GLOBAL STATUS WHERE Variable_name IN ('Uptime', 'Queries', 'Slow_queries')}) };
    my (undef, $threshold) = $dbh->selectrow_array(q{SHOW GLOBAL VARIABLES LIKE 'long_query_time'});

    my $uptime  = $stats{Uptime} || 0;
    my $queries = $stats{Queries} || 0;
    my $slow    = $stats{Slow_queries} || 0;

    return [$self->HTTP_OK, {
        success              => 1,
        uptime               => sprintf('%d+%02d:%02d:%02d', int($uptime / 86400), int($uptime / 3600) % 24, int($uptime / 60) % 60, $uptime % 60),
        queries              => int($queries),
        slow_queries         => int($slow),
        slow_query_threshold => $threshold,
        slow_per_million     => $queries ? 0 + sprintf('%.2f', 1_000_000 * $slow / $queries) : 0,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
