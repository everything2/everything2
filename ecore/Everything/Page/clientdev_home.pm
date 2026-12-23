package Everything::Page::clientdev_home;

use Moose;
extends 'Everything::Page';

=head1 NAME

Everything::Page::clientdev_home - E2 Client Development homepage

=head1 DESCRIPTION

Shows registered E2 clients and allows registration of new clients. The clientdev group's weblog
is GET /api/clientdev_home.

=head1 METHODS

=head2 buildReactData($REQUEST)

Returns list of registered clients and permissions.

=cut

sub buildReactData {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;
    my $USER = $REQUEST->user;
    my $NODE = $REQUEST->node;

    # Get all e2client nodes
    my @clients = $DB->getNodeWhere({}, 'e2client', 'title');
    my @client_list = ();

    foreach my $client (@clients) {
        push @client_list, {
            node_id => $client->{node_id},
            title => $client->{title},
            version => $client->{version} || ''
        };
    }

    # Check if user can create new clients
    my $can_create = $DB->isApproved($USER, $NODE);

    # Get N-Wing group info
    my $nwing = $DB->getNode('N-Wing', 'usergroup');
    my $nwing_data = {};
    if ($nwing) {
        $nwing_data = {
            node_id => $nwing->{node_id},
            title => $nwing->{title}
        };
    }

    return {
        type => 'clientdev_home',
        clients => \@client_list,
        can_create => $can_create,
        nwing => $nwing_data
    };
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>

=cut
