use Object::Pad;

class Everything::API::poll :isa(Everything::API);

use namespace::autoclean;
use Everything::Dates;

## no critic (ProhibitBuiltinHomonyms)

sub routes
{
  return {
    'POST /vote'        => 'submit_vote',
    'POST /delete_vote' => 'delete_vote',
  }
}

sub submit_vote
{
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Check if user is logged in
  if (!$user || $REQUEST->is_guest || $user->node_id <= 0) {
    return [$self->HTTP_OK, { success => 0, error => "You must be logged in to vote" }];
  }

  # Get POST data
  my $data = $REQUEST->JSON_POSTDATA;
  if (!$data) {
    return [$self->HTTP_BAD_REQUEST, { error => "Missing request data" }];
  }

  my $poll_id = $data->{poll_id};
  my $choice = $data->{choice};

  # Validate required fields
  if (!defined $poll_id || !defined $choice) {
    return [$self->HTTP_BAD_REQUEST, { error => "Missing required fields: poll_id and choice" }];
  }

  # Validate choice is a number
  if ($choice !~ /^\d+$/) {
    return [$self->HTTP_BAD_REQUEST, { error => "Invalid choice: must be a number" }];
  }

  # Get the poll
  my $poll = $DB->getNodeById($poll_id);
  if (!$poll || $poll->{type}{title} ne 'e2poll') {
    return [$self->HTTP_NOT_FOUND, { error => "Poll not found" }];
  }

  # Check if poll is open for voting
  if ($poll->{poll_status} ne 'current' && $poll->{poll_status} ne 'open') {
    return [$self->HTTP_BAD_REQUEST, {
      error => "This poll is not open for voting",
      poll_status => $poll->{poll_status}
    }];
  }

  # Parse poll options to validate choice
  my @options = split /\s*\n\s*/, $poll->{doctext};
  if ($choice < 0 || $choice >= scalar(@options)) {
    return [$self->HTTP_BAD_REQUEST, {
      error => "Invalid choice: must be between 0 and " . (scalar(@options) - 1),
      num_options => scalar(@options)
    }];
  }

  # Record the vote. The table holds one row per voter per poll, so only a vote that adds a
  # row counts.
  my $added = $DB->{dbh}->do(
    'INSERT IGNORE INTO pollvote (pollvote_id, voter_user, choice, votetime) VALUES (?, ?, ?, ?)',
    undef, int($poll->{node_id}), int($user->node_id), int($choice), Everything::Dates->stored(time()));
  unless ($added && $added > 0) {
    return [$self->HTTP_OK, {
      success => 0,
      error => "You have already voted on this poll",
      previous_vote => $DB->sqlSelect('choice', 'pollvote',
        'voter_user=' . int($user->node_id) . ' AND pollvote_id=' . int($poll->{node_id})),
    }];
  }

  $poll = $self->_retally($poll);
  my @results = split ',', $poll->{e2poll_results} || '';
  my $author = $DB->getNodeById($poll->{poll_author});
  my $author_name = $author ? $author->{title} : 'Unknown';

  return [$self->HTTP_OK, {
    success => 1,
    message => "Vote recorded successfully",
    poll => {
      node_id => $poll->{node_id},
      title => $poll->{title},
      poll_author => $poll->{poll_author},
      author_name => $author_name,
      question => $poll->{question},
      options => \@options,
      poll_status => $poll->{poll_status},
      e2poll_results => \@results,
      totalvotes => $poll->{totalvotes},
      userVote => int($choice)
    }
  }];
}

sub delete_vote
{
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Check if user is an admin/god
  unless ($user && $user->is_admin()) {
    return [$self->HTTP_FORBIDDEN, { error => 'Admin access required' }];
  }

  # Get POST data
  my $data = $REQUEST->JSON_POSTDATA;
  if (!$data) {
    return [$self->HTTP_BAD_REQUEST, { error => 'Missing request data' }];
  }

  my $poll_id = $data->{poll_id};
  my $voter_user = $data->{voter_user};

  # Validate required field
  if (!defined $poll_id) {
    return [$self->HTTP_BAD_REQUEST, { error => 'Missing required field: poll_id' }];
  }

  # Get the poll
  my $poll = $DB->getNodeById($poll_id);
  if (!$poll || $poll->{type}{title} ne 'e2poll') {
    return [$self->HTTP_NOT_FOUND, { error => 'Poll not found' }];
  }

  # Delete votes. A voter_user that is given must be a user id; never fall through to
  # deleting every vote because it wasn't one.
  my $deleted_count = 0;
  if (defined $voter_user) {
    my $voter_id = $self->as_id($voter_user);
    return [$self->HTTP_OK, { success => 0, error => 'voter_user must be a user id' }] unless $voter_id;
    # Delete vote for specific user
    my $where = 'voter_user=' . $voter_id . ' AND pollvote_id=' . int($poll->{node_id});
    my ($vote) = $DB->sqlSelect('choice', 'pollvote', $where);

    if (defined $vote) {
      my $result = $DB->sqlDelete('pollvote', $where);
      $deleted_count = 1;
    }
  } else {
    # Delete all votes for this poll
    my $votes = $DB->sqlSelectMany('choice', 'pollvote',
      'pollvote_id=' . $poll->{node_id});

    while (my $row = $votes->fetchrow_hashref()) {
      $deleted_count++;
    }

    $DB->sqlDelete('pollvote', 'pollvote_id=' . $poll->{node_id});
  }

  $poll = $self->_retally($poll);
  my $total_votes = $poll->{totalvotes};

  return [$self->HTTP_OK, {
    success => 1,
    message => "Deleted $deleted_count vote(s)",
    deleted_count => $deleted_count,
    poll_id => $poll->{node_id},
    new_total => $total_votes,
    e2poll_results => [ map { int($_) } split(',', $poll->{e2poll_results} // '') ]
  }];
}

# Set the poll's tally from the votes recorded for it, on a fresh copy of the poll, and
# return that copy. Counting rows rather than adding to a cached total keeps the tally right
# when votes arrive together.
sub _retally
{
  my ($self, $poll) = @_;
  my $DB = $self->DB;
  my $poll_id = int($poll->{node_id});
  my $dbh = $DB->{dbh};

  # One count-and-write at a time per poll, so an older count is never written over a newer one
  my $lock = "e2_poll_$poll_id";
  my ($got) = eval { $dbh->selectrow_array('SELECT GET_LOCK(?, 5)', undef, $lock) };
  my $ok = eval { $poll = $self->_count_votes($poll_id) || $poll; 1 };
  my $err = $@;
  eval { $dbh->do('SELECT RELEASE_LOCK(?)', undef, $lock) if $got; 1 } or $self->devLog("could not release $lock");
  die $err unless $ok;
  return $poll;
}

sub _count_votes
{
  my ($self, $poll_id) = @_;
  my $DB = $self->DB;
  my $poll = $DB->getNodeById($poll_id, 'force') or return;

  my @options = split /\s*\n\s*/, ($poll->{doctext} // '');
  my @results = (0) x scalar(@options);
  my $total_votes = 0;
  my $rows = $DB->{dbh}->selectall_arrayref(
    'SELECT choice, COUNT(*) FROM pollvote WHERE pollvote_id = ? GROUP BY choice', undef, $poll_id) || [];
  foreach my $row (@$rows) {
    my ($choice, $count) = @$row;
    next unless $choice >= 0 && $choice < scalar(@options);
    $results[$choice] = $count;
    $total_votes += $count;
  }

  $poll->{e2poll_results} = join(',', @results);
  $poll->{totalvotes} = $total_votes;
  $DB->updateNode($poll, -1);
  return $poll;
}

1;
