use Object::Pad;

class Everything::API::simple_usergroup_editor :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::simple_usergroup_editor - the usergroups a member may edit, and one of them

=head1 DESCRIPTION

  GET /api/simple_usergroup_editor
  GET /api/simple_usergroup_editor?for_usergroup=<node id>

Editors may edit every usergroup, other members the ones they own. The staff groups (gods, e2gods,
Content Editors) are admin-only, for editors and owners alike, as in the usergroups API, which makes
the changes: see C<is_staff> in L<Everything::Node::usergroup>. Someone with no group to edit
gets C<no_access>. C<for_usergroup> opens one of the listed groups: its members, and who is
ignoring it.

=cut

sub routes { return { 'GET /' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $APP  = $self->APP;
    my $user = $REQUEST->user;

    my @usergroups = $self->_editable_groups($user);
    return [$self->HTTP_OK, { success => 1, no_access => 1 }] unless @usergroups;

    my $result = {
        success => 1, usergroups => \@usergroups,
        selected_usergroup => undef, members => [], ignoring_users => [],
    };

    # Only a group from the list can be opened
    my ($wanted) = ($REQUEST->param('for_usergroup') || '') =~ /\A([0-9]+)\z/;
    my ($chosen) = $wanted ? grep { $_->{node_id} == $wanted } @usergroups : ();
    my $usergroup = $chosen && $DB->getNodeById($chosen->{node_id});
    return [$self->HTTP_OK, $result] unless $usergroup;

    $result->{selected_usergroup} = { node_id => int($usergroup->{node_id}), title => $usergroup->{title} };

    # A group can hold other groups, which have no last-seen time
    foreach my $member_id (@{ $usergroup->{group} || [] }) {
        my $member = $DB->getNodeById($member_id) or next;
        my $show_lasttime = $member->{lasttime} && $APP->get_blessed_node($member)->shows_lasttime_to($user);
        push @{ $result->{members} }, {
            node_id  => int($member->{node_id}),
            title    => $member->{title},
            lasttime => $show_lasttime ? $member->{lasttime} : undef,
        };
    }

    my $csr = $DB->sqlSelectMany('messageignore_id', 'messageignore', 'ignore_node=' . int($usergroup->{node_id}));
    while (my $row = $csr->fetchrow_hashref) {
        my $ignorer = $DB->getNodeById($row->{messageignore_id}) or next;
        push @{ $result->{ignoring_users} }, { node_id => int($ignorer->{node_id}), title => $ignorer->{title} };
    }

    return [$self->HTTP_OK, $result];
}

sub _editable_groups {
    my ($self, $user) = @_;
    my $DB  = $self->DB;
    my $APP = $self->APP;
    return if $user->is_guest;

    my $csr = $user->is_editor
        ? $DB->sqlSelectMany('node_id, title', 'node',
            'type_nodetype=' . $DB->getType('usergroup')->{node_id}, 'ORDER BY title')
        : $DB->sqlSelectMany('node.node_id, node.title', 'nodeparam JOIN node on nodeparam.node_id=node.node_id',
            "paramkey='usergroup_owner' AND paramvalue='" . int($user->node_id) . "'", 'ORDER BY node.title');

    my @groups;
    while (my $row = $csr->fetchrow_hashref) {
        my $group = $APP->node_by_id($row->{node_id}) or next;   # deleted since the list was read
        next if !$user->is_admin && $group->is_staff;
        push @groups, { node_id => int($row->{node_id}), title => $row->{title} };
    }
    return @groups;
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
