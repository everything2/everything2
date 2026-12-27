package Everything::API::blind_voting_booth;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::blind_voting_booth - a random writeup to vote on, without saying whose it is

=head1 DESCRIPTION

  GET /api/blind_voting_booth

Members only. C<writeup> is one they haven't voted on and may, with its C<parent> e2node and their
C<votesLeft>. The booth is blind: this never sends the author or the reputation. Both come back from
the vote itself (L<Everything::API::vote>). With nothing to show it answers C<state> instead:
C<no_votes_left> or C<no_writeups>.

=cut

# Most random numbers between the first writeup and the last aren't one, so it takes a few goes
my $ATTEMPTS = 30;

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my $votes_left = int($user->NODEDATA->{votesleft} || 0);
    return [$self->HTTP_OK, { success => 1, state => 'no_votes_left' }] unless $votes_left;

    my $writeup = $self->_random_unvoted($user->NODEDATA)
        or return [$self->HTTP_OK, { success => 1, state => 'no_writeups' }];
    my $parent = $self->DB->getNodeById($writeup->{parent_e2node});

    return [$self->HTTP_OK, {
        success   => 1,
        writeup   => { node_id => int($writeup->{node_id}), title => $writeup->{title}, doctext => $writeup->{doctext} },
        parent    => $parent ? { node_id => int($parent->{node_id}), title => $parent->{title} } : undef,
        votesLeft => $votes_left,
    }];
}

sub _between { my ($first, $last) = @_; return $first + int(rand($last - $first + 1)); }

sub _random_unvoted {
    my ($self, $USER) = @_;
    my ($DB, $APP) = ($self->DB, $self->APP);
    my ($first, $last) = $DB->sqlSelect('min(writeup_id), max(writeup_id)', 'writeup');
    return unless $last;

    for (1 .. $ATTEMPTS) {
        my $id = $DB->sqlSelect('writeup_id', 'writeup', 'writeup_id=' . _between($first, $last)) or next;
        my $writeup = $DB->getNodeById($id) or next;

        # Not their own, nor one nobody may vote on (Webster's definitions, prevent_vote)
        next if $writeup->{author_user} == $USER->{user_id};
        next if $APP->writeupIsUnvotable($writeup) || $APP->hasVoted($writeup, $USER);
        return $writeup;
    }
    return;
}

__PACKAGE__->meta->make_immutable;
1;
