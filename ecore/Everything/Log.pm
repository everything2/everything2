package Everything::Log;

use strict;
use warnings;
use JSON ();
use Paws;
use POSIX ();

=head1 NAME

Everything::Log - where the app says what happened, and reports what went wrong

=head1 SYNOPSIS

  $self->devLog("changed $count of them");                                 # any class of ours, see Everything::Globals
  Everything::Log->event('homenode_image_upload', { user => $name });

=head1 DESCRIPTION

  dev         in development only, in F</tmp/development.log>
  to_file     in the app's own log file, which in production is inside the container and goes when it does
  event       one line of JSON in the container's log (CloudWatch), for what's to be searched
  report      an error or a warning, to EventBridge (C<e2-app-errors> and C<e2-uninitialized-errors>). In production only

L<Everything> has every warning, and every error nothing catches, come to C<warned> and C<died>.

=head1 METHODS

=head2 dev($entry)

The entry says which package and line wrote it.

=cut

sub dev
{
  my ($class, $entry) = @_;
  return unless $Everything::CONF->environment eq 'development';
  my ($package, undef, $line) = caller;
  return _append($ENV{E2_DEV_LOG} || '/tmp/development.log', "$package:$line - $entry");
}

=head2 to_file($entry)

A file for each hour.

=cut

sub to_file
{
  my ($class, $entry) = @_;
  return _append($Everything::CONF->logdirectory . POSIX::strftime('/e2app.%Y%m%d%H.log', gmtime), $entry);
}

sub _append
{
  my ($file, $entry) = @_;
  open my $log, '>>', $file or die "Could not open log: '$file': '$!'";
  print {$log} POSIX::strftime('%a %b %d %R%p', localtime) . ': ' . ($entry // '') . "\n";
  close $log or die "Could not write to '$file': '$!'";
  return 1;
}

=head2 line($text)

A line for a job to print, saying when it was and which process.

=cut

sub line
{
  my ($class, $text) = @_;
  chomp $text;
  return '[' . localtime() . "][$$][" . $0 =~ s{.*/}{}r . "] $text\n";
}

=head2 event($name, \%fields)

  E2EVENT {"event":"homenode_image_upload","outcome":"saved","time":"Tue Dec 29 05:30:00 2026 UTC","user":"someone"}

=cut

sub event
{
  my ($class, $name, $fields) = @_;
  my $entry = { event => $name, time => scalar(gmtime) . ' UTC', %{ $fields || {} } };
  my $json = eval { JSON->new->canonical->utf8->encode($entry) } // qq({"event":"$name","error":"unencodable"});
  print {*STDERR} "E2EVENT $json\n";
  return;
}

=head2 warned($warning), died($error)

What perl calls for a warning, and for an error. An error that something is going to catch is left to it.

=cut

sub warned
{
  my ($class, $warning) = @_;
  $class->dev("Sent warning: $warning");
  return $class->report(warning => $warning || '');
}

sub died
{
  my ($class, $error) = @_;
  return if $^S;
  $error = "DIE handler: $error";
  $class->dev("Sent error: $error");
  return $class->report(error => $error);
}

=head2 server_error($line)

A 5xx the app answered with. The line already has what may be said about its request (L<Everything::ServerErrorLog>),
so nothing's added: the request's form fields could be a password.

=cut

sub server_error
{
  my ($class, $line) = @_;
  local ($Everything::HTML::USER, $Everything::HTML::REQUEST, $Everything::HTML::NODE) = (undef, undef, undef);
  $class->dev($line);
  return $class->report(error => $line);
}

=head2 report($kind, $message)

Send an C<error> or a C<warning>, with the call stack, the build, and the request, member and page it happened to.

=cut

sub report
{
  my ($class, $kind, $message) = @_;
  my $CONF = $Everything::CONF;
  return unless $CONF->is_production;

  local $SIG{__DIE__} = 'DEFAULT';    # what goes wrong in here would come back here
  local $@ = undef;
  my $events = eval { Paws->service('CloudWatchEvents', region => $CONF->current_region) } or return;

  my $detail = {
    type           => $kind,
    message        => $message,
    callstack      => [ _call_stack() ],
    build_id       => $CONF->last_commit || 'unknown',
    build_id_short => $CONF->last_commit_short || 'unknown',
  };

  # These are empty strings until the request has loaded them
  my ($USER, $REQUEST, $NODE) = ($Everything::HTML::USER, $Everything::HTML::REQUEST, $Everything::HTML::NODE);
  $detail->{user} = $USER->{title} if ref $USER;
  @$detail{qw(node_id title)} = @$NODE{qw(node_id title)} if ref $NODE;
  if (ref $REQUEST)
  {
    # What went wrong may be the request itself, so report without what can't be read from it
    my %from = (url => 'url', request_method => 'request_method', params => 'truncated_params');
    foreach my $name (keys %from)
    {
      my $method = $from{$name};
      eval { $detail->{$name} = $REQUEST->$method; 1 } or $detail->{$name} = 'unreadable';
    }
  }

  return eval { $events->PutEvents(Entries => [{
    EventBusName => 'com.everything2.' . ($message =~ /^Use of uninitialized value/ ? 'uninitialized' : 'errors'),
    Source       => 'e2.webapp',
    DetailType   => 'E2 Application Error',
    Detail       => JSON->new->utf8->encode($detail),
  }]) };
}

# The calls that led to it, the first of them first, without the ones in here
sub _call_stack
{
  my @stack;
  for (my $i = 0; my (undef, $file, $line, $sub) = caller $i; $i++)
  {
    unshift @stack, "$file:$line:$sub" unless $file eq __FILE__;
  }
  return @stack;
}

1;
