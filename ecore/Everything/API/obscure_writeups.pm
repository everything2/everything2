package Everything::API::obscure_writeups;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::obscure_writeups - a few writeups nobody has voted up or down

=head1 DESCRIPTION

  GET /api/obscure_writeups

Members only. Five at random with a reputation of 0, different ones each time.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    my @writeups;
    foreach my $node (@{ $self->APP->obscure_writeups }) {
        my ($parent, $author) = ($node->parent, $node->author);
        next if grep { !$_ || $_->isa('Everything::Node::null') } $parent, $author;
        push @writeups, {
            node_id      => int($node->node_id),
            title        => $node->title,
            parent_title => $parent->title,
            author       => $author->title,
            author_id    => int($author->node_id),
        };
    }

    return [$self->HTTP_OK, { success => 1, writeups => \@writeups }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
