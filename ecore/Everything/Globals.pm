package Everything::Globals;

use strict;
use warnings;
use Sub::Util qw(set_subname);

=head1 NAME

Everything::Globals - the process's shared services, as methods

=head1 SYNOPSIS

  package Everything::Something;
  use Everything::Globals;

  sub count { my ($self) = @_; return $self->DB->sqlSelect('COUNT(*)', 'node'); }

=head1 DESCRIPTION

C<use Everything::Globals> gives a class these methods, whatever kind of class it is (Moose, Object::Pad
or plain):

  DB        the database (Everything::NodeBase)
  APP       the application (Everything::Application)
  CONF      the configuration (Everything::Configuration)
  printLog  APP's, for short
  devLog    APP's, for short

They return what C<Everything::initEverything> set up: one of each per process, looked up on every call
and stored on nobody. A process serves one request at a time (Starman forks its workers), so these don't
depend on the request. Whatever does, the user and the page and the parameters, is on the
L<Everything::Request> that's passed along instead.

=head2 What goes where

=over

=item * L<Everything::Constants>: what is the same everywhere and never changes, such as a date or the id of
a node the code depends on.

=item * L<Everything::Configuration>: what can differ between the sites the code runs on (production, a
development site), read from the environment or a file. It may use the constants; they use nothing.

=item * here: the live objects that do the work.

=back

=cut

# Object::Pad names this once, for a debugger we don't have, and perl -w says so each time a process starts
# unless somebody else names it too
{ no warnings 'once'; push @Devel::MAT::Dumper::MORE_ROOTS, (); }    ## no critic (ProhibitNoWarnings)

my %SERVICE = (
    DB   => sub { return $Everything::DB },
    APP  => sub { return $Everything::APP },
    CONF => sub { return $Everything::CONF },
);
my @LOGS    = qw(printLog devLog);

sub import {
    my $class = caller;
    foreach my $name (keys %SERVICE) {
        my $service = $SERVICE{$name};
        # a copy for each class: naming a sub renames it everywhere
        _method($class, $name, sub { return $service->(); });
    }
    foreach my $name (@LOGS) {
        # goto, so the log names the line that called this one
        _method($class, $name, sub { shift; unshift @_, $Everything::APP; goto &{ $Everything::APP->can($name) } });
    }
    return;
}

# The name makes it the class's own method. Without it namespace::autoclean would take it away again.
sub _method {
    my ($class, $name, $code) = @_;
    no strict 'refs';    ## no critic (ProhibitNoStrict)
    *{"${class}::$name"} = set_subname("${class}::$name", $code);
    return;
}

1;
