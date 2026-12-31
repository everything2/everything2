package Everything::AWS;

use strict;
use warnings;
use Digest::SHA qw(hmac_sha256 hmac_sha256_hex sha256_hex);
use Encode ();
use HTTP::Tiny;
use JSON ();
use POSIX ();
use Time::HiRes ();
use Time::Local ();

=head1 NAME

Everything::AWS - the few calls the site makes to AWS

=head1 SYNOPSIS

  Everything::AWS->call(events => 'PutEvents', { Entries => [ ... ] });
  Everything::AWS->put_object($bucket, $key, $bytes, { 'Content-Type' => 'application/xml' });
  my $bytes = Everything::AWS->get_object($bucket, $key);

=head1 DESCRIPTION

A call dies if it can't be made, saying what AWS answered. One that fails for a moment (AWS is busy, or can't be
reached) is tried again first.

A call that fails, needs another try or takes over a second is a line in the server's log, as reporting it as an error
would be another call:

  E2EVENT {"action":"PutEvents","event":"aws_call","outcome":"failed","said":"503","seconds":3.1,"service":"events","tries":2,...}

The calls are signed as whoever the environment says: the task's role, which the container gives keys for, or
C<AWS_ACCESS_KEY_ID>, C<AWS_SECRET_ACCESS_KEY> and C<AWS_SESSION_TOKEN>. Without either, a call dies.

=cut

# How each service is asked: in JSON for this group of actions, or as a form for this version of it. A report is made
# while a visitor waits for their page, so it's given up on sooner.
my %SERVICES = (
  events         => { json => 'AWSEvents', timeout => 3, tries => 2 },
  logs           => { json => 'Logs_20140328', timeout => 3, tries => 2 },
  secretsmanager => { json => 'secretsmanager' },
  monitoring     => { form => '2010-08-01' },
  email          => { form => '2010-12-01', signed_for => 'ses' },
);

my $TRIES        = 4;
my $TIMEOUT      = 10;
my $FILE_TIMEOUT = 60;
my $SLOW         = 1;                         # seconds
my $KEYS_FROM    = 'http://169.254.170.2';    # the container's own address for them
my $KEYS_LEFT    = 240;                       # seconds they must still be good for

my $keys;

sub _region { return $Everything::CONF->current_region }

=head1 METHODS

=head2 call($service, $action, \%params, $expected)

Returns what it answered: a hash from a service that's asked in JSON, or else the XML. A refusal that matches
C<$expected> still dies, but isn't logged as a failure.

=cut

sub call
{
  my ($class, $service, $action, $params, $expected) = @_;
  my $how  = $SERVICES{$service} or die "there's no AWS service called '$service' here\n";
  my %call = (what => $action, expected => $expected, method => 'POST', service => $how->{signed_for} // $service,
    host => join('.', $service, _region(), 'amazonaws.com'), path => '/', timeout => $how->{timeout} // $TIMEOUT, tries => $how->{tries} // $TRIES);

  if ($how->{json})
  {
    my $answer = $class->_ask(%call, content => JSON->new->utf8->canonical->encode($params || {}),
      headers => { 'Content-Type' => 'application/x-amz-json-1.1', 'X-Amz-Target' => "$how->{json}.$action" });
    return length $answer ? JSON::decode_json($answer) : {};
  }

  my %form = (Action => $action, Version => $how->{form}, _form_fields('', $params || {}));
  return $class->_ask(%call, content => join('&', map { _escaped($_) . '=' . _escaped($form{$_}) } sort keys %form),
    headers => { 'Content-Type' => 'application/x-www-form-urlencoded' });
}

=head2 write_log($group, $stream, \%entry, $time)

Puts a line in a CloudWatch log, as JSON, and makes the stream if it's the first one there. The time is in
milliseconds, and now if it's left out.

=cut

sub write_log
{
  my ($class, $group, $stream, $entry, $time) = @_;
  my %stream = (logGroupName => $group, logStreamName => $stream);
  my %line   = (timestamp => int($time // Time::HiRes::time() * 1000), message => JSON->new->canonical->encode($entry));
  my $put    = sub { return $class->call(logs => 'PutLogEvents', { %stream, logEvents => [ \%line ] }, @_) };

  return 1 if eval { $put->(qr/ResourceNotFound/) };
  die $@ unless $@ =~ /ResourceNotFound/;
  eval { $class->call(logs => 'CreateLogStream', \%stream, qr/ResourceAlreadyExists/) } || 1;    # someone else may have just made it
  $put->();
  return 1;
}

=head2 put_object($bucket, $key, $bytes, \%headers)

=head2 get_object($bucket, $key)

=cut

sub put_object
{
  my ($class, $bucket, $key, $bytes, $headers) = @_;
  $class->_ask($class->_object($bucket, $key), what => "putting $bucket/$key", method => 'PUT', content => $bytes, headers => $headers || {});
  return 1;
}

sub get_object
{
  my ($class, $bucket, $key) = @_;
  return $class->_ask($class->_object($bucket, $key), what => "getting $bucket/$key", method => 'GET', content => '', headers => {});
}

sub _object
{
  my ($class, $bucket, $key) = @_;
  return (service => 's3', host => 's3-' . _region() . '.amazonaws.com', timeout => $FILE_TIMEOUT, tries => $TRIES,
    path => join('/', '', $bucket, map { _escaped($_) } split m{/}, $key, -1));
}

# { A => { B => ['x'] } } is A.B.member.1=x
sub _form_fields
{
  my ($name, $value) = @_;
  return map { _form_fields(length $name ? "$name.$_" : $_, $value->{$_}) } keys %$value if ref $value eq 'HASH';
  return map { _form_fields("$name.member." . ($_ + 1), $value->[$_]) } 0 .. $#$value if ref $value eq 'ARRAY';
  $value =~ s/\r?\n/\r\n/g;    # as a form has them
  return ($name => $value);
}

sub _escaped
{
  my ($text) = @_;
  $text = Encode::encode_utf8($text);
  $text =~ s/([^A-Za-z0-9._~-])/sprintf '%%%02X', ord $1/ge;
  return $text;
}

# --- Asking ---

sub _ask
{
  my ($class, %call) = @_;
  utf8::downgrade($call{content}, 'or say so') or die "$call{what}: the content has to be bytes\n";

  my $began = Time::HiRes::time();
  my ($tries, $said) = (0);
  my $answer = eval { $class->_try_until_answered(\%call, \$tries, \$said) };
  my $failure = defined $answer ? undef : $@;
  my $seconds = Time::HiRes::time() - $began;
  my $failed  = $failure && !($call{expected} && $failure =~ $call{expected});
  _log(\%call, { outcome => $failed ? 'failed' : 'done', tries => $tries, seconds => 0 + sprintf('%.1f', $seconds), said => $failure // $said })
    if $failed || $tries > 1 || $seconds > $SLOW;

  die $failure if $failure;
  return $answer;
}

# The answer. $tries and $said are how often it was asked, and what was wrong the last time.
sub _try_until_answered
{
  my ($class, $call, $tries, $said) = @_;
  while ($$tries < $call->{tries})
  {
    my $answer = $class->_send(%$call, headers => { %{$call->{headers}}, $class->_signature(%$call, keys => $class->_keys, time => time) });
    $$tries++;
    my $not_taken = $answer->{success} && _not_taken($answer->{content});
    return $answer->{content} // '' if $answer->{success} && !$not_taken;

    $$said = $not_taken || _failure($answer);
    last unless $answer->{status} =~ /^(?:429|5\d\d)$/ || $$said =~ /Throttl|TooManyRequests|LimitExceeded|SlowDown|RequestTimeout/;
    $class->_wait($$tries) if $$tries < $call->{tries};
  }
  die "$call->{what}: $$said\n";
}

# An event can be refused in an answer that says all went well
sub _not_taken
{
  my ($content) = @_;
  return unless ($content // '') =~ /"FailedEntryCount"\s*:\s*[1-9]/;
  my ($entry) = grep { $_->{ErrorCode} } @{ JSON::decode_json($content)->{Entries} || [] };
  return join ' ', 'not taken:', grep { defined } @{ $entry || {} }{qw(ErrorCode ErrorMessage)};
}

# To the server's own log, which takes no call. An address someone's mail was for stays out of it.
sub _log
{
  my ($call, $fields) = @_;
  $fields->{said} = $fields->{said} =~ s/\s+\z//r =~ s/[^\s<>"]+@[^\s<>"]+/(address)/gr if defined $fields->{said};
  return eval { require Everything::Log; Everything::Log->event(aws_call => { service => $call->{service}, action => $call->{what}, %$fields }); 1 };
}

sub _send
{
  my ($class, %call) = @_;
  return HTTP::Tiny->new(agent => 'everything2', timeout => $call{timeout}, verify_SSL => 1, keep_alive => 0)
    ->request($call{method}, "https://$call{host}$call{path}", { headers => $call{headers}, content => $call{content} });
}

# A little longer each time, and not all of the workers at once
sub _wait
{
  my ($class, $try) = @_;
  return Time::HiRes::sleep(0.1 * 2**$try * (0.5 + rand));
}

# What AWS said was wrong. HTTP::Tiny's own failures (no connection) have the status 599 and say why in the content.
sub _failure
{
  my ($answer) = @_;
  my $said = $answer->{content} // '';
  my ($code, $message);
  if ($answer->{status} != 599)
  {
    my $json = eval { JSON::decode_json($said) };
    ($code, $message) = ref $json eq 'HASH' ? ($json->{__type}, $json->{message} // $json->{Message})
      : map { $said =~ m{<$_>(.*?)</$_>}s ? $1 : undef } qw(Code Message);
    $said = '';
  }
  return join ' ', grep { defined && length } $answer->{status}, $code, $message, $said =~ s/\s+\z//r;
}

# --- Signing (AWS calls it Signature Version 4) ---

# The headers that sign this call: the time, who it's from, and proof that they sent just this
sub _signature
{
  my ($class, %call) = @_;
  my $time    = POSIX::strftime('%Y%m%dT%H%M%SZ', gmtime $call{time});
  my $digest  = sha256_hex($call{content});
  my ($id, $secret, $token) = @{$call{keys}}{qw(id secret token)};
  my %added   = ('X-Amz-Date' => $time, 'X-Amz-Content-Sha256' => $digest, $token ? ('X-Amz-Security-Token' => $token) : ());

  my %signed  = map { lc $_->[0] => $_->[1] } [ Host => $call{host} ], map { my $from = $_; map { [ $_ => $from->{$_} ] } keys %$from } $call{headers}, \%added;
  my $names   = join ';', sort keys %signed;
  my $request = join "\n", $call{method}, $call{path}, '', (map { "$_:$signed{$_}" } sort keys %signed), '', $names, $digest;

  my $day     = substr $time, 0, 8;
  my @scope   = ($day, _region(), $call{service}, 'aws4_request');
  my $key     = "AWS4$secret";
  $key = hmac_sha256($_, $key) foreach @scope;
  my $proof   = hmac_sha256_hex(join("\n", 'AWS4-HMAC-SHA256', $time, join('/', @scope), sha256_hex($request)), $key);

  return (%added, Authorization => 'AWS4-HMAC-SHA256 Credential=' . join('/', $id, @scope) . ", SignedHeaders=$names, Signature=$proof");
}

# { id, secret, token }. The container's are kept until shortly before they run out.
sub _keys
{
  my ($class) = @_;
  return { id => $ENV{AWS_ACCESS_KEY_ID}, secret => $ENV{AWS_SECRET_ACCESS_KEY}, token => $ENV{AWS_SESSION_TOKEN} }
    if $ENV{AWS_ACCESS_KEY_ID} && $ENV{AWS_SECRET_ACCESS_KEY};
  return $keys if $keys && $keys->{until} - $KEYS_LEFT > time;

  my $path   = $ENV{AWS_CONTAINER_CREDENTIALS_RELATIVE_URI} or die "there are no keys for AWS here\n";
  my $answer = $class->_ask_container($path);
  my $given  = $answer->{success} ? eval { JSON::decode_json($answer->{content}) } : undef;
  die "the container gave no keys for AWS: $answer->{status}\n" unless ref $given eq 'HASH' && $given->{AccessKeyId};

  my ($year, $month, @rest) = ($given->{Expiration} // '') =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)/;
  $keys = { id => $given->{AccessKeyId}, secret => $given->{SecretAccessKey}, token => $given->{Token},
    until => $year ? Time::Local::timegm(reverse(@rest), $month - 1, $year) : 0 };
  return $keys;
}

sub _ask_container
{
  my ($class, $path) = @_;
  my $answer;
  foreach my $try (1 .. $TRIES)
  {
    $answer = HTTP::Tiny->new(timeout => 2)->get("$KEYS_FROM$path");
    last if $answer->{success};
    $class->_wait($try) if $try < $TRIES;
  }
  return $answer;
}

1;
