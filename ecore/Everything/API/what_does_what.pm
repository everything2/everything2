package Everything::API::what_does_what;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::what_does_what - the site's superdocs and what each is for

=head1 DESCRIPTION

  GET /api/what_does_what

Editors only. One section per node type, its nodes by title, with what the C<superdoc documentation>
setting says about each. Admins also get restricted_superdocs and settings.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Editors only' }] unless $user->is_editor;

    my $setting       = $DB->getNode('superdoc documentation', 'setting');
    my $documentation = ($setting && $self->APP->getVars($setting)) || {};

    my @sections;
    foreach my $name (qw(superdoc oppressor_superdoc), $user->is_admin ? qw(restricted_superdoc setting) : ()) {
        my $type = $DB->getType($name) or next;
        my $about_type = $DB->getNode("$name documentation", 'setting');
        my $nodes = $DB->{dbh}->selectall_arrayref('SELECT node_id, title FROM node WHERE type_nodetype = ? ORDER BY title',
            { Slice => {} }, $type->{node_id});
        push @sections, {
            type         => $name,
            nodes        => [ map { {
                node_id       => int($_->{node_id}),
                title         => $_->{title},
                documentation => $documentation->{ $_->{node_id} } || undef,
            } } @$nodes ],
            docSettingId => $about_type ? int($about_type->{node_id}) : undef,
        };
    }

    return [$self->HTTP_OK, {
        success          => 1,
        sections         => \@sections,
        mainDocSettingId => $setting ? int($setting->{node_id}) : undef,
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
