use Object::Pad;

class Everything::Node::e2poll :isa(Everything::Node::document);

# The poll that's open for votes now, if there is one
sub current
{
  my ($class) = @_;
  my $id = $class->DB->{dbh}->selectrow_array("SELECT e2poll_id FROM e2poll WHERE poll_status = 'current' ORDER BY e2poll_id LIMIT 1");
  return $id ? $class->APP->node_by_id($id) : undef;
}

# Which answer they chose, counted from 0. Undef if they haven't voted.
sub vote_of
{
  my ($self, $user) = @_;
  return scalar $self->DB->{dbh}->selectrow_array('SELECT choice FROM pollvote WHERE pollvote_id = ? AND voter_user = ?', undef,
    $self->node_id, $user->node_id);
}

1;
