package Everything::API::e2_staff;

use Moose;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::e2_staff - who the editors, gods, chanops and sigtitle members are

=head1 DESCRIPTION

  GET /api/e2_staff

Public. Each list is C<[{ node_id, title }]>. C<inactive> is the gods who aren't in e2gods.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;

    my $members = sub {
        my ($title) = @_;
        my $group = $self->APP->node_by_name($title, 'usergroup') or return [];
        return [ map { { node_id => int($_->node_id), title => $_->title } } grep { $_->type->title eq 'user' } @{ $group->group } ];
    };

    # 0 +: a number used as a key would be sent as text
    my $gods   = $members->('e2gods');
    my %active = map { (0 + $_->{node_id} => 1) } @$gods;

    return [$self->HTTP_OK, {
        success  => 1,
        editors  => $members->('Content Editors'),
        gods     => $gods,
        inactive => [ grep { !$active{ 0 + $_->{node_id} } } @{ $members->('gods') } ],
        sigtitle => $members->('sigtitle'),
        chanops  => $members->('chanops'),
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
