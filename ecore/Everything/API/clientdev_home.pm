package Everything::API::clientdev_home;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::clientdev_home - the registered clients and the clientdev group's weblog

=head1 DESCRIPTION

  GET /api/clientdev_home?nextweblog=<n>

For members of the clientdev usergroup, and admins. Five entries at a time, newest first, ending at
the C<nextweblog>th. Everyone else is refused; their page shows no weblog.

  GET /api/clientdev_home/clients

Public. The registered clients by title, and the N-Wing group (C<nwing>, null when there isn't one).

=cut

my $INTERVAL = 5;

sub routes { return { "/" => "list", "clients" => "clients" }; }

sub clients {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    my $nwing = $DB->getNode('N-Wing', 'usergroup');
    return [$self->HTTP_OK, {
        success => 1,
        clients => [ map { { node_id => int($_->{node_id}), title => $_->{title}, version => $_->{version} || '' } }
            $DB->getNodeWhere({}, 'e2client', 'title') ],
        nwing   => $nwing ? { node_id => int($nwing->{node_id}), title => $nwing->{title} } : undef,
    }];
}

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $APP  = $self->APP;
    my $user = $REQUEST->user;

    my $clientdev = $DB->getNode('clientdev', 'usergroup');
    return [$self->HTTP_OK, { success => 0, error => 'You are not a member of clientdev.' }]
        unless $clientdev && !$user->is_guest && $DB->isApproved($user->NODEDATA, $clientdev);

    my $log_id = int($clientdev->{node_id});

    # Admins and the group's owner can take entries off
    my $owner_id   = $APP->getParameter($log_id, 'usergroup_owner');
    my $can_remove = $user->is_admin || ($owner_id && $user->node_id == $owner_id);

    my ($end_at) = ($REQUEST->param('nextweblog') || '') =~ /\A\s*([0-9]{1,9})/;
    $end_at = int($end_at || 0) || $INTERVAL;
    my $offset = $end_at > $INTERVAL ? $end_at - $INTERVAL : 0;
    my $where  = "weblog_id=$log_id AND removedby_user=0";

    my $csr = $DB->sqlSelectMany('to_node, linkedtime', 'weblog', $where,
        "ORDER BY linkedtime DESC LIMIT $INTERVAL OFFSET $offset");
    my @entries;
    while (my $row = $csr->fetchrow_hashref) {
        my $node = $DB->getNodeById($row->{to_node}) or next;
        next if $node->{type}{title} eq 'draft';
        next unless $APP->weblog_entry_readable($user, $node->{node_id});

        my $author = $DB->getNodeById($node->{author_user});
        push @entries, {
            node_id    => int($node->{node_id}),
            title      => $node->{title},
            author     => $author ? $author->{title} : 'Unknown',
            author_id  => $author ? int($author->{node_id}) : 0,
            linkedtime => $row->{linkedtime},
            # Raw doctext: the client renders it (links and all) through renderE2Content
            content    => $node->{doctext} // '',
            type       => $node->{type}{title},
        };
    }

    my $has_older = $DB->sqlSelect('linkedtime', 'weblog', $where, "ORDER BY linkedtime DESC LIMIT 1 OFFSET $end_at");

    return [$self->HTTP_OK, {
        success    => 1,
        entries    => \@entries,
        weblog_id  => 0 + $log_id,
        can_remove => $can_remove ? \1 : \0,
        has_older  => $has_older ? \1 : \0,
        has_newer  => $offset > 0 ? \1 : \0,
        next_older => $end_at + $INTERVAL,
        next_newer => $end_at > $INTERVAL ? $end_at - $INTERVAL : 0,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::weblog>

=cut
