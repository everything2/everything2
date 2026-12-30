#!/usr/bin/perl -w
#
# Apache limits how much one address can ask for at a time (mod_qos, in etc/templates/apache2.conf.erb). This asks the
# running server, as settings for a module that isn't there can be skipped without a word.

use strict;
use warnings;
use IO::Socket::INET;
use Test::More;

my $HOST = 'localhost';
sub connected { return IO::Socket::INET->new(PeerAddr => $HOST, PeerPort => 80, Proto => 'tcp', Timeout => 5) }
plan skip_all => 'no web server here' unless connected();

# Addresses nobody has, new for each run: one that's over the limit stays so for some seconds
my $n = 0;
my $somebody = sub { return join '.', 198, 18 + int rand 2, int rand 256, 1 + (++$n + $$) % 250 };

# A request that has been begun, and can't be answered until the rest of it comes
my $begun = sub {
  my ($address) = @_;
  my $socket = connected() or die "no connection: $!\n";
  print {$socket} "POST /api/sessions/create HTTP/1.1\r\nHost: $HOST\r\nX-Forwarded-For: $address\r\nContent-Type: application/json\r\nContent-Length: 2\r\n\r\n";
  $socket->flush;
  return $socket;
};
my $asked = sub {
  my ($address) = @_;
  my $socket = connected() or die "no connection: $!\n";
  print {$socket} "GET /robots.txt HTTP/1.1\r\nHost: $HOST\r\nX-Forwarded-For: $address\r\nConnection: close\r\n\r\n";
  my $answer = do { local $/ = undef; <$socket> } // '';
  return wantarray ? ($answer =~ m{\AHTTP/1.1 (\d+)}, $answer) : ($answer =~ m{\AHTTP/1.1 (\d+)})[0];
};

subtest 'at once' => sub {
  my ($busy, $other) = ($somebody->(), $somebody->());
  my @waiting = map { $begun->($busy) } 1 .. 7;
  select undef, undef, undef, 0.5;
  my ($status, $answer) = $asked->($busy);
  is($status, 429, 'an address with seven requests being answered has to wait');
  like($answer, qr/^Retry-After: 10\r$/m, '... is told for how long');
  like($answer, qr/Too many requests from your address/, '... and why');
  is($asked->($other), 200, 'another address is answered');
  close $_ foreach @waiting;

  my $again;
  foreach (1 .. 50) { $again = $asked->($busy); last if $again == 200; select undef, undef, undef, 0.2 }
  is($again, 200, 'and so is the first, when those are done');
};

subtest 'in ten seconds' => sub {
  my $busy = $somebody->();
  my @statuses = map { scalar $asked->($busy) } 1 .. 110;
  is((grep { $_ != 200 } @statuses[0 .. 97]) + 0, 0, 'nearly a hundred are answered');
  is($statuses[-1], 429, 'and no more after that');
};

subtest 'our own addresses' => sub {
  my @waiting = map { $begun->('10.1.2.3') } 1 .. 12;
  select undef, undef, undef, 0.3;
  is($asked->('10.1.2.3'), 200, 'have no limit');
  close $_ foreach @waiting;
};

done_testing();
