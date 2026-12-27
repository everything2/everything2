package Everything::API::voting_oracle;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::voting_oracle - how a member has voted

=head1 DESCRIPTION

  GET /api/voting_oracle

Members only, their own votes: how many, how many up, and what share they are of all votes and of the
writeups there are to vote on (Webster 1913's aren't). C<no_votes> when there are none yet.

=cut

sub routes { return { "/" => "show" }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my ($votes, $up) = $DB->{dbh}->selectrow_array(
        'SELECT COUNT(*), SUM(weight = 1) FROM vote WHERE voter_user = ? AND weight BETWEEN -1 AND 1', undef, $user->node_id);

    return [$self->HTTP_OK, {
        success       => 1,
        no_votes      => 1,
        is_level_zero => $self->APP->getLevel($user->NODEDATA) == 0 ? 1 : 0,
    }] unless $votes;

    my $all_votes = $DB->sqlSelect('COUNT(*)', 'vote') || 1;
    my $webster   = $DB->getNode('Webster 1913', 'user');
    my $votable   = $DB->sqlSelect('COUNT(*)', 'writeup') - ($webster ? $DB->sqlSelect('COUNT(*)', 'node',
        'type_nodetype=' . $DB->getType('writeup')->{node_id} . " AND author_user=$webster->{node_id}") : 0);
    $votable = 1 if $votable <= 0;

    return [$self->HTTP_OK, {
        success                => 1,
        vote_count             => int($votes),
        upvote_count           => int($up),
        downvote_count         => $votes - $up,
        percent_of_all_votes   => sprintf('%.4f', 100 * $votes / $all_votes),
        percent_upvotes        => sprintf('%.3f', 100 * $up / $votes),
        percent_writeups_voted => sprintf('%.3f', 100 * $votes / $votable),
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
