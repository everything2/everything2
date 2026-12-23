package Everything::API::topic_archive;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

use Everything::SecurityLog qw(SECLOG_GIFTSHOP_TOPIC);

=head1 NAME

Everything::API::topic_archive - the log of room topic changes

=head1 DESCRIPTION

  GET /api/topic_archive?startat=<n>

Members only. Newest first, 50 at a time, from C<startat>.

=cut

my $PAGE_SIZE = 50;

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    my $startat = $REQUEST->param('startat') || 0;
    $startat =~ s/[^0-9]//g;
    $startat = int($startat || 0);

    # Only room topic changes
    my $where = 'seclog_event=' . SECLOG_GIFTSHOP_TOPIC
        . q{ AND seclog_time>'2011-01-22 00:00:00' AND seclog_details LIKE '%changed room topic%'};

    my ($total) = $DB->sqlSelect('count(*)', 'seclog', $where);
    $total = int($total || 0);

    my @entries;
    my $csr = $DB->sqlSelectMany('*', 'seclog', $where, "order by seclog_time DESC limit $startat,$PAGE_SIZE");
    while (my $row = $csr->fetchrow_hashref) {
        push @entries, { time => $row->{seclog_time}, details => $row->{seclog_details} };
    }
    $csr->finish;

    return [$self->HTTP_OK, {
        success    => 1,
        entries    => \@entries,
        startat    => 0 + $startat,
        pageSize   => $PAGE_SIZE,
        totalCount => $total,
        hasNext    => ($startat + $PAGE_SIZE) < $total ? \1 : \0,
        hasPrev    => $startat > 0 ? \1 : \0,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
