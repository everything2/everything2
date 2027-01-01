use Object::Pad;

class Everything::API::obscure_writeups :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::obscure_writeups - a few writeups nobody has voted up or down

=head1 DESCRIPTION

  GET /api/obscure_writeups

Members only. Five at random with a reputation of 0, different ones each time.

=cut

sub routes { return { 'GET /' => 'list' }; }

sub list {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    # Webster 1913's definitions have none because nobody can vote on them
    my $DB = $self->DB;
    my ($writeup, $definition, $webster) = map { $DB->getNode(@$_)->{node_id} }
        [ 'writeup', 'nodetype' ], [ 'definition', 'writeuptype' ], [ 'Webster 1913', 'user' ];
    my $ids = $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM node JOIN writeup ON node_id=writeup_id
        WHERE type_nodetype=? AND reputation=0 AND author_user<>? AND wrtype_writeuptype<>? ORDER BY RAND() LIMIT 5',
        undef, $writeup, $webster, $definition);

    my @writeups;
    foreach my $node (grep { $_ } map { $self->APP->node_by_id($_) } @$ids) {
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

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
