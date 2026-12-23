package Everything::API::ip2name;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::ip2name - which members last signed in from an address

=head1 DESCRIPTION

  GET /api/ip2name?ipaddy=<address, or the start of one>

Admin-only: IP2Name is a restricted_superdoc. It scans every member's settings, so with no address
it returns an empty list without looking.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Access denied. Administrators only.' }]
        unless $REQUEST->user->is_admin;

    my $ipaddy = $REQUEST->param('ipaddy') || '';
    my @results;

    if ($ipaddy) {
        # The address is stored URL-encoded inside the settings text
        my $like = $ipaddy;
        $like =~ s/\./\%\%2e/g;
        $like = "\%ipaddy=$like\%";

        my $csr = $DB->sqlSelectMany('setting_id', 'setting', 'vars like ' . $DB->quote($like));
        while (my ($id) = $csr->fetchrow) {
            my $node = $DB->getNodeById($id) or next;
            push @results, { node_id => int($node->{node_id}), title => $node->{title} };
        }
    }

    return [$self->HTTP_OK, { success => 1, ipaddy => $ipaddy, results => \@results }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
