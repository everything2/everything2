package Everything::API::manna_from_heaven;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::manna_from_heaven - how much the staff have written lately

=head1 DESCRIPTION

  GET /api/manna_from_heaven?days=<n>

Editors only. The writeups each member of Content Editors and e2gods created in the last C<days>
days (30 unless given, at most 365), by name.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Editors only' }] unless $REQUEST->user->is_editor;

    my $days = $REQUEST->int_param('days', 30);
    $days = 365 if $days > 365;

    # Someone in both groups is listed once
    my %staff = map { $_->node_id => $_->title } grep { $_->type->title eq 'user' }
        map { @{ $_->group } } grep { $_ } map { $self->APP->node_by_name($_, 'usergroup') } 'Content Editors', 'e2gods';

    my $writeup = $DB->getType('writeup')->{node_id};
    my @writeups = map {
        my $count = $DB->sqlSelect('count(*)', 'node',
            "type_nodetype=$writeup AND author_user=$_ AND TO_DAYS(NOW())-TO_DAYS(createtime) <= $days");
        { username => $staff{$_}, user_id => int($_), count => int($count || 0) };
    } sort { $staff{$a} cmp $staff{$b} } keys %staff;

    return [$self->HTTP_OK, { success => 1, numdays => 0 + $days, writeups => \@writeups }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
