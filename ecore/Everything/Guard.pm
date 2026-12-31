package Everything::Guard;

use strict;
use warnings;
use parent 'Exporter';
use Carp ();
use mro ();
use Scalar::Util ();
use Sub::Util ();
use Everything::Security ();

our @EXPORT = qw(guard);    ## no critic (ProhibitAutomaticExportation)

=head1 NAME

Everything::Guard - say what has to be true before an API handler runs

=head1 SYNOPSIS

  package Everything::API::gifts;
  use Everything::Guard;

  sub give { my ($self, $REQUEST) = @_; ... }
  sub take { my ($self, $REQUEST, $gift, $user) = @_; ... }

  sub _may_take
  {
    my ($handler, $self, $REQUEST, $id) = @_;
    my $gift = $self->_gift($id) or return [$self->HTTP_OK, { success => 0, error => 'No such gift' }];
    return $self->$handler($REQUEST, $gift, $REQUEST->user);
  }

  guard NoGuest       => qw(give);
  guard one_at_a_time => qw(give);
  guard \&_may_take   => qw(take);

=head1 DESCRIPTION

C<guard> puts a check in front of handlers the class has, its own or inherited, for every caller: the
router, another method, a test. A second guard on the same handler goes in front of the first. Put the
guards at the end of the file, where they read as the list of who may do what.

The guards with a name are the permissions in L<Everything::Security>, which are the same ones pages use
(someone they don't let in gets a 401), and

  one_at_a_time  for spending a balance: one request at a time for each member, starting from their
                 current row

Anything else is a function of the class's own. It gets the handler and the handler's arguments, and
either refuses or calls the handler, with whatever it loaded on the way.

It works on any kind of class (Object::Pad or plain), and C<guards_on> says what a class declared.

=cut

my $SPEND_LOCK_WAIT = 10;

my %DECLARED;    # class => { handler => [guards, first declared first] }

sub guard
{
  my ($guard, @handlers) = @_;
  my $class = caller;
  my $check = ref $guard eq 'CODE' ? $guard : $guard eq 'one_at_a_time' ? \&_one_at_a_time : _let_in($guard);
  my $name = ref $guard eq 'CODE' ? Sub::Util::subname($guard) =~ s/.*:://r : $guard;

  foreach my $handler (@handlers)
  {
    my $code = $class->can($handler) or Carp::croak("guard: $class has no '$handler'");
    no strict 'refs';           ## no critic (ProhibitNoStrict)
    no warnings 'redefine';     ## no critic (ProhibitNoWarnings)
    # The name makes it the class's own method, so namespace::autoclean leaves it alone
    *{"${class}::$handler"} = Sub::Util::set_subname("${class}::$handler", sub { return $check->($code, @_) });
    push @{ $DECLARED{$class}{$handler} }, $name;
  }
  return;
}

# { handler => [guards] } for a class, with what it inherits
sub guards_on
{
  my ($class) = @_;
  my %on;
  foreach my $isa (reverse @{ mro::get_linear_isa($class) })
  {
    push @{ $on{$_} }, @{ $DECLARED{$isa}{$_} } foreach keys %{ $DECLARED{$isa} || {} };
  }
  return \%on;
}

sub _let_in
{
  my ($permission) = @_;
  Carp::croak("guard: there's no permission called '$permission'") unless Everything::Security::is_permission($permission);
  return sub {
    my ($handler, $self, $REQUEST, @args) = @_;
    return [$self->HTTP_UNAUTHORIZED] unless Everything::Security::lets_in($permission, $REQUEST->user);
    return $self->$handler($REQUEST, @args);
  };
}

# One spending request per member at a time (GP, C!s, votes, eggs, tokens), each starting from the
# member's current row and vars rather than this worker's cached copy.
sub _one_at_a_time
{
  my ($handler, $self, $REQUEST, @args) = @_;

  my $user = $REQUEST->user;
  return $self->$handler($REQUEST, @args)
    unless Scalar::Util::blessed($user) && $user->isa('Everything::Node::user') && !$user->is_guest;

  my $dbh  = $self->DB->{dbh};
  my $lock = 'e2_spend_' . int($user->node_id);
  my ($got) = eval { $dbh->selectrow_array('SELECT GET_LOCK(?, ?)', undef, $lock, $SPEND_LOCK_WAIT) };
  return [$self->HTTP_OK, { success => 0, error => 'Still working on your last request. Please try again.' }]
    unless $got;

  my @result;
  my $ok = eval {
    $self->DB->getCache->checkAgain;    # for whoever it's spent on
    $self->refresh_request_user($REQUEST);
    @result = wantarray ? $self->$handler($REQUEST, @args) : scalar $self->$handler($REQUEST, @args);
    1;
  };
  my $err = $@;
  eval { $dbh->do('SELECT RELEASE_LOCK(?)', undef, $lock); 1 } or $self->devLog("could not release $lock");
  die $err unless $ok;
  return wantarray ? @result : $result[0];
}

1;
