package Everything::API::vote;

use Moose;
extends 'Everything::API';

# API endpoint for casting votes on writeups
# POST /api/vote/writeup/:id
# Body: { weight: 1 or -1 }

sub routes {
    return { "writeup/:id" => "cast_vote(:id)" };
}

sub cast_vote {
    my ( $self, $REQUEST, $writeup_id ) = @_;

    my $user = $REQUEST->user;

    # Check if user is logged in
    if ( $user->is_guest ) {
        return [
            $self->HTTP_OK,
            { success => 0, error => 'You must be logged in to vote' }
        ];
    }

    # Get request data
    my $data   = $REQUEST->JSON_POSTDATA;
    my $weight = int( $data->{weight} || 0 );

    # Validate inputs
    $writeup_id = int( $writeup_id || 0 );
    unless ($writeup_id) {
        return [
            $self->HTTP_OK,
            { success => 0, error => 'Missing or invalid writeup_id' }
        ];
    }

    unless ( $weight == 1 || $weight == -1 ) {
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'Vote weight must be 1 (upvote) or -1 (downvote)'
            }
        ];
    }

    # Get writeup node
    my $writeup = $self->APP->node_by_id($writeup_id);
    unless ( $writeup && $writeup->type->title eq 'writeup' ) {
        return [ $self->HTTP_OK,
            { success => 0, error => 'Writeup not found' } ];
    }

    # Check if user is the author
    if ( $writeup->author_user == $user->node_id ) {
        return [
            $self->HTTP_OK,
            { success => 0, error => 'You cannot vote on your own writeup' }
        ];
    }

    # Webster definitions and writeups marked prevent_vote take no votes
    if ( $self->APP->writeupIsUnvotable($writeup) ) {
        return [
            $self->HTTP_OK,
            { success => 0, error => "This writeup can't be voted on" }
        ];
    }

    if ( $self->APP->isSuspended( $user->NODEDATA, 'vote' ) ) {
        return [
            $self->HTTP_OK,
            { success => 0, error => 'Your voting has been suspended' }
        ];
    }

    # Check if user has already voted
    my $existing_vote = $self->DB->sqlSelectHashref( '*', 'vote',
        'voter_user=' . $user->node_id . ' AND vote_id=' . $writeup_id );

    # If user has already voted with the same weight, don't allow duplicate vote
    if ( $existing_vote && $existing_vote->{weight} == $weight ) {
        return [
            $self->HTTP_OK,
            { success => 0, error => 'You have already cast this vote' }
        ];
    }

    # Check user voting power (only needed for new votes, not vote changes)
    unless ($existing_vote) {
        my $votes_left = $user->votesleft;
        unless ( $votes_left && $votes_left > 0 ) {
            return [
                $self->HTTP_OK,
                { success => 0, error => 'You have no votes remaining' }
            ];
        }
    }

    # The vote, the member's remaining votes, the writeup's totals, XP and GP
    my $USER = $user->NODEDATA;
    unless (
        $self->APP->record_vote(
            $writeup->NODEDATA, $USER, $weight, $existing_vote ? $existing_vote->{weight} : undef
        )
      )
    {
        return [ $self->HTTP_OK,
            { success => 0, error => 'Failed to cast vote' } ];
    }

    # Achievements: the voter's vote count, and the author's reputation and XP
    $self->APP->check_achievements( $user->node_id, 'vote' );
    $self->APP->check_achievements( $writeup->author_user, 'reputation', 'experience' );

    # Get updated vote counts (these are calculated on-the-fly from vote table)
    my $updated_writeup = $self->APP->node_by_id($writeup_id);
    my $upvotes         = $updated_writeup->upvotes;
    my $downvotes       = $updated_writeup->downvotes;

    # Reveal the author -- only ever returned post-vote, so the blind voting
    # booth (BlindVotingBooth.js) stays blind until the user commits a vote.
    my $author = $self->APP->node_by_id( $writeup->author_user );
    my $author_data =
      $author
      ? { node_id => int( $author->node_id ), title => $author->title }
      : undef;

    return [
        $self->HTTP_OK,
        {
            success => 1,
            message => $existing_vote
            ? 'Vote changed successfully'
            : 'Vote cast successfully',
            writeup_id      => $writeup_id,
            weight          => $weight,
            votes_remaining => int( $USER->{votesleft} || 0 ),
            reputation      => int( $updated_writeup->NODEDATA->{reputation} || 0 ),
            upvotes         => $upvotes,
            downvotes       => $downvotes,
            author          => $author_data
        }
    ];
}

# Spends from the member's own balances: one at a time, from fresh values
around [qw(cast_vote)] => \&Everything::API::one_spend_at_a_time;

__PACKAGE__->meta->make_immutable;
1;
