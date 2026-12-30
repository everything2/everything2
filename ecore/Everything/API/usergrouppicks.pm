use Object::Pad;

class Everything::API::usergrouppicks :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;

=head1 NAME

Everything::API::usergrouppicks - the writeups and documents usergroups keep lists of

=head1 DESCRIPTION

  GET  /api/usergrouppicks?view_weblog=<usergroup id>
  POST /api/usergrouppicks/unlink

The list is for members: the groups with their counts, and with C<view_weblog> that group's
entries. The gods' and Content Editors' lists are for editors. Unlinking is for admins.

=cut

# Not offered in the list of groups
my %UNLISTED = map { $_ => 1 } (165580, 923653, 114);
# gods and Content Editors
my %EDITORS_ONLY = map { $_ => 1 } (114, 923653);

sub routes {
    return {
        '/'      => 'list',
        'unlink' => 'unlink_node',
    };
}

sub list {
    my ($self, $REQUEST) = @_;
    my $APP  = $self->APP;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    my $webloggables_node = $DB->getNode('webloggables', 'setting');
    return [$self->HTTP_OK, {success => 0, error => 'Configuration not found'}]
        unless $webloggables_node;

    my @groups;
    foreach my $id (keys %{ Everything::Settings->of($webloggables_node) }) {
        next if $UNLISTED{$id};
        my $group = $DB->getNodeById($id) or next;
        my ($count) = $DB->sqlSelect('count(*)', 'weblog', "weblog_id='$id' AND removedby_user=''");
        push @groups, { node_id => int($id), title => $group->{title}, count => int($count || 0) };
    }
    @groups = sort { lc($a->{title}) cmp lc($b->{title}) } @groups;

    my $result = { success => 1, groups => \@groups, viewWeblog => undef };

    (my $view_weblog = $REQUEST->param('view_weblog') || '') =~ s/[^0-9]//g;
    $view_weblog = int($view_weblog || 0);
    return [$self->HTTP_OK, $result] unless $view_weblog;

    return [$self->HTTP_OK, { %$result, success => 0, error => 'You do not have permission to view this group.' }]
        if $EDITORS_ONLY{$view_weblog} && !$user->is_editor;

    my $group = $DB->getNodeById($view_weblog);
    return [$self->HTTP_OK, { %$result, success => 0, error => 'Group not found' }] unless $group;

    my @entries;
    my $skipped = 0;
    my $csr = $DB->sqlSelectMany('*', 'weblog', "weblog_id='$view_weblog' AND removedby_user=''", 'order by tstamp desc');
    while (my $ref = $csr->fetchrow_hashref) {
        my $N = $DB->getNodeById($ref->{to_node});
        unless ($N) { $skipped++; next; }
        next unless $APP->can_read_node_as($N->{node_id}, $user);

        my $linker = $DB->getNodeById($ref->{linkedby_user});
        push @entries, {
            node_id     => int($ref->{to_node}),
            title       => $N->{title},
            timestamp   => $ref->{tstamp},
            linker_id   => $ref->{linkedby_user} ? int($ref->{linkedby_user}) : undef,
            linker_name => $linker ? $linker->{title} : undef,
        };
    }
    $csr->finish;

    return [$self->HTTP_OK, {
        %$result,
        viewWeblog    => int($group->{node_id}),
        viewGroupName => $group->{title},
        entries       => \@entries,
        skippedCount  => $skipped,
    }];
}

sub unlink_node {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $user->is_admin;

    my $data = $REQUEST->JSON_POSTDATA;
    my $weblog_id = $data->{weblog_id};
    my $node_id = $data->{node_id};

    return [$self->HTTP_OK, {success => 0, error => 'Missing weblog_id'}]
        unless $weblog_id && $weblog_id =~ /^\d+$/;

    return [$self->HTTP_OK, {success => 0, error => 'Missing node_id'}]
        unless $node_id && $node_id =~ /^\d+$/;

    my $DB = $self->DB;
    my $USER_DATA = $user->NODEDATA;

    # Update the weblog entry to mark it as removed
    my $result = $DB->sqlUpdate(
        'weblog',
        { removedby_user => $USER_DATA->{user_id} },
        "weblog_id='$weblog_id' AND to_node='$node_id'"
    );
    return [$self->HTTP_OK, {success => 0, error => 'That node is not linked to this group'}]
        unless $result > 0;

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Node unlinked from group',
    }];
}


1;
