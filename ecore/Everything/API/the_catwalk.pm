package Everything::API::the_catwalk;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::the_catwalk - every stylesheet, and the one you're using

=head1 DESCRIPTION

  GET /api/the_catwalk?ListNodesOfType_Sort=<sort>&filter_user=<name>&filter_user_not=1&next=<n>

Members only. 100 at a time, from C<next>. The sort is one of nameA, nameD, createA and createD,
else by title; without one, the member's own setting decides. C<filter_user> lists only what that
user or usergroup made, or with C<filter_user_not> everything else.

=cut

my $PAGE_SIZE = 100;

my %SORT = (
    nameA   => 'title ASC',
    nameD   => 'title DESC',
    createA => 'createtime ASC',
    createD => 'createtime DESC',
);

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my $ref = sub {
        my ($node) = @_;
        return ref $node ? { node_id => int($node->{node_id}), title => $node->{title} } : undef;
    };

    my $VARS   = $user->VARS;
    my $sort   = $REQUEST->param('ListNodesOfType_Sort') || $VARS->{ListNodesOfType_Sort} || '0';
    my $offset = $REQUEST->int_param('next', 0);
    $offset = 0 if $offset < 0;

    my $name   = $REQUEST->param('filter_user');
    my $maker  = $name ? $DB->getNode($name, 'user') || $DB->getNode($name, 'usergroup') : undef;
    my $except = $REQUEST->param('filter_user_not') ? 1 : 0;

    my $where = 'type_nodetype=' . $DB->getType('stylesheet')->{node_id};
    $where .= ' AND author_user' . ($except ? '!=' : '=') . int($maker->{node_id}) if $maker;

    my $total = $DB->sqlSelect('COUNT(*)', 'node', $where);
    my $csr   = $DB->sqlSelectMany('node_id, title, author_user, createtime', 'node', $where,
        'ORDER BY ' . ($SORT{$sort} || $SORT{nameA}) . " LIMIT $offset, $PAGE_SIZE");

    my @stylesheets;
    while (my $row = $csr->fetchrow_hashref) {
        push @stylesheets, {
            node_id    => int($row->{node_id}),
            title      => $row->{title},
            author     => $ref->($DB->getNodeById($row->{author_user})),
            createtime => $row->{createtime},
        };
    }
    $csr->finish;

    return [$self->HTTP_OK, {
        success          => 1,
        stylesheets      => \@stylesheets,
        current_style    => $ref->($VARS->{userstyle} && $DB->getNodeById($VARS->{userstyle})),
        has_custom_style => length($VARS->{customstyle} // '') ? \1 : \0,
        current_sort     => $sort,
        filter           => { user_name => $maker ? $maker->{title} : '', is_not => $except ? \1 : \0 },
        pagination       => { offset => 0 + $offset, limit => $PAGE_SIZE, total => int($total || 0) },
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::API::customstyle>, L<Everything::PureGates>

=cut
