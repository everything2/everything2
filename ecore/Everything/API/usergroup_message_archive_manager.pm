use Object::Pad;

class Everything::API::usergroup_message_archive_manager :isa(Everything::API);

use namespace::autoclean;

# Which usergroups keep the messages sent to them, and turning that on and off. Admins only.
#
#   GET  /api/usergroup_message_archive_manager
#   POST /api/usergroup_message_archive_manager/apply
#     { changes: [ { group_id, action } ] }   action '1'=disable, '2'=enable

sub routes {
    return { 'GET /' => 'status', 'POST /apply' => 'apply' };
}

sub status {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, {success => 0, error => 'This tool is restricted to administrators.'}]
        unless $REQUEST->user->is_admin;

    return [$self->HTTP_OK, {success => 1, %{ $self->_status }}];
}

sub apply {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;

    return [$self->HTTP_OK, {success => 0, error => 'This tool is restricted to administrators.'}]
        unless $user->is_admin;

    my $data = $REQUEST->JSON_POSTDATA;
    $data = {} unless ref $data eq 'HASH';
    my $changes = ref $data->{changes} eq 'ARRAY' ? $data->{changes} : [];

    my $applied = $self->_apply($user, $changes);

    return [$self->HTTP_OK, {
        success => 1,
        changes => $applied,
        %{ $self->_status },
    }];
}

# Every usergroup and whether it keeps its messages, by title, with how many do and don't
sub _status {
    my ($self) = @_;
    my ($DB, $APP) = ($self->DB, $self->APP);

    my @usergroups;
    my $csr = $DB->sqlSelectMany('node_id', 'node', 'type_nodetype=' . $DB->getType('usergroup')->{node_id});
    while (my ($id) = $csr->fetchrow_array) {
        my $group = $APP->node_by_id($id) or next;
        push @usergroups, { group_id => int($id), group_title => $group->title, is_archiving => $group->keeps_messages };
    }
    $csr->finish;

    my $num_archiving = grep { $_->{is_archiving} } @usergroups;
    my $archive_doc   = $DB->getNode('usergroup message archive', 'superdoc');
    return {
        archive_node_id   => $archive_doc ? int($archive_doc->{node_id}) : undef,
        usergroups        => [ sort { lc($a->{group_title}) cmp lc($b->{group_title}) } @usergroups ],
        num_archiving     => $num_archiving,
        num_not_archiving => @usergroups - $num_archiving,
    };
}

# Make these changes for $user, passing over what isn't one. Returns those made.
sub _apply {
    my ($self, $user, $changes) = @_;

    my @applied;
    foreach my $change (@$changes) {
        next unless ref $change eq 'HASH';
        my ($id, $action) = map { $_ // '' } @$change{qw(group_id action)};
        next unless $id =~ /\A\d+\z/ && $action =~ /\A[12]\z/;

        my $group = $self->APP->node_by_id($id) or next;
        my $done = $action eq '1' ? $group->remove_parameter('allow_message_archive', $user)
            : $group->set_parameter('allow_message_archive', 1, $user);
        push @applied, { group_id => int($id), group_title => $group->title, action => $action eq '1' ? 'disabled' : 'enabled' } if $done;
    }
    return \@applied;
}

1;
