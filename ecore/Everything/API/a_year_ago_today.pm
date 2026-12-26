package Everything::API::a_year_ago_today;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::a_year_ago_today - what was written on this day in a past year

=head1 DESCRIPTION

  GET /api/a_year_ago_today?yearsago=<n>&startat=<n>

Public. Oldest first, 50 at a time, from C<startat>; C<yearsago> is 1 unless given.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;

    # Digits only, and no more than MySQL takes
    my ($yearsago, $startat) = map {
        my $number = $REQUEST->param($_) // '';
        $number =~ s/[^0-9]//g;
        int(substr($number, 0, 9) || 0);
    } qw(yearsago startat);
    $yearsago ||= 1;

    my $previous = $self->APP->previous_years_nodes($yearsago, $startat);

    return [$self->HTTP_OK, {
        success      => 1,
        current_year => (localtime)[5] + 1900,
        yearsago     => $yearsago,
        startat      => $startat,
        count        => $previous->{count},
        nodes        => $previous->{nodes},
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
