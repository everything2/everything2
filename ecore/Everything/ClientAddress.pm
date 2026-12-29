package Everything::ClientAddress;

use strict;
use warnings;
use Everything::Globals;

=head1 NAME

Everything::ClientAddress - the address a request comes from, and which addresses are kept out

=head1 SYNOPSIS

  my $ip = Everything::ClientAddress->current;
  return if Everything::ClientAddress->blocked($ip);

=head1 METHODS

=head2 current()

The address this request comes from, or '' if there isn't one.

Each proxy in front of the app (the load balancer, then Apache) adds the address it was asked from to the end of
C<X-Forwarded-For>, and C<REMOTE_ADDR> is the last of them. So it's the last address that isn't one of ours. What's
before it is whatever the client sent, and isn't believed. If all of them are ours, as in development, it's the
first.

=cut

sub current
{
  my ($class) = @_;
  my $address = '';
  foreach my $hop (reverse grep { length } map { s/^\s+|\s+$//gr } split /,/,
    join(',', $ENV{HTTP_X_FORWARDED_FOR} // '', $ENV{REMOTE_ADDR} // ''))
  {
    $address = $hop;
    last unless $class->is_ours($hop);
  }
  return $address;
}

=head2 is_ours($address)

Whether it's a private, loopback or link-local address, which only our own machines have. The client's can't be.

=cut

my $IPV4 = qr/\A(?:::ffff:)?((?:\d{1,3}\.){3}\d{1,3})\z/i;

sub is_ours
{
  my ($class, $address) = @_;
  $address //= '';
  if ($address =~ $IPV4)
  {
    my ($first, $second) = split /\./, $1;
    return 1 if $first == 0 || $first == 10 || $first == 127;
    return 1 if $first == 169 && $second == 254 || $first == 192 && $second == 168;
    return $first == 172 && $second >= 16 && $second <= 31 ? 1 : 0;
  }
  # ::1, fc00::/7 and fe80::/10
  return $address =~ /^(?:::1|f[cd][0-9a-f]{0,2}:|fe[89ab][0-9a-f]?:)/i ? 1 : 0;
}

=head2 blocked($address)

The entry of the IP blacklist that keeps it out, as the address or the range (C<192.0.2.0 - 192.0.2.255>), or nothing.
One address is blocked for C<blacklist_interval>; a range until it's taken off (#4465).

=cut

sub blocked
{
  my ($class, $address) = @_;
  my $dbh = $class->DB->{dbh};
  my ($one) = $dbh->selectrow_array('SELECT ipblacklist_ipaddress FROM ipblacklist WHERE ipblacklist_ipaddress=?
    AND ipblacklist_timestamp > DATE_SUB(NOW(), INTERVAL ' . $class->CONF->blacklist_interval . ')', {}, $address);
  return $one if $one;

  # INET_ATON of anything but an IPv4 address is NULL, which is in no range
  my ($range) = $dbh->selectrow_array(q{SELECT CONCAT(INET_NTOA(min_ip), ' - ', INET_NTOA(max_ip)) FROM ipblacklistrange
    WHERE INET_ATON(?) BETWEEN min_ip AND max_ip}, {}, $address);
  return $range;
}

=head2 is_infected($address)

Whether it's one the configuration says to watch: an account that connects from one is marked infected.

=cut

sub is_infected
{
  my ($class, $address) = @_;
  return scalar grep { $_ eq $address } @{ $class->CONF->infected_ips };
}

1;
