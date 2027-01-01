use Object::Pad;

class Everything::Node::collaboration :isa(Everything::Node::document);

use POSIX ();

# One of them edits it at a time. A lock runs out this many seconds after they opened the form or last saved.
my $LOCK_LASTS = 15 * 60;

# Members (the collaboration's approved list), editors and admins can work on a
# collaboration. Anyone can read one that has been made public.
sub can_access
{
  my ($self, $user) = @_;

  return $user->is_editor || $user->has_role($self) ? 1 : 0;
}

sub can_read_node
{
  my ($self, $user) = @_;
  return 1 if $self->NODEDATA->{public};
  return $self->can_access($user);
}

# Who is editing it, as an id: 0 for nobody, which it is once their lock has run out
sub locked_by
{
  my ($self) = @_;
  my ($holder, $since) = @{$self->NODEDATA}{qw(lockedby_user locktime)};
  return 0 unless $holder && $since;
  return $since lt POSIX::strftime('%Y-%m-%d %H:%M:%S', localtime(time() - $LOCK_LASTS)) ? 0 : int($holder);
}

# May they edit it now? Editors and admins may take over someone else's lock.
sub can_edit_now
{
  my ($self, $user) = @_;
  return 0 unless $self->can_access($user);
  my $holder = $self->locked_by;
  return !$holder || $holder == $user->node_id || $user->is_editor ? 1 : 0;
}

# Marks it as $user's to edit, or with none as nobody's, for a caller that goes on to save it
sub set_lock
{
  my ($self, $user) = @_;
  $self->NODEDATA->{locktime} = $user ? POSIX::strftime('%Y-%m-%d %H:%M:%S', localtime) : undef;
  $self->NODEDATA->{lockedby_user} = $user ? $user->node_id : 0;
  return;
}

# The same, saved. Whether they may have it is for the caller to have checked.
sub save_lock
{
  my ($self, $user) = @_;
  $self->set_lock($user);
  return $self->DB->updateNode($self->NODEDATA, -1);
}

# Who is in it: [ { node_id, title, type } ]
sub members
{
  my ($self) = @_;
  my @members = map { $self->APP->node_by_id($_) || () } @{$self->NODEDATA->{group} || []};
  return [ map { { node_id => int($_->node_id), title => $_->title, type => $_->type->title } } @members ];
}

1;
