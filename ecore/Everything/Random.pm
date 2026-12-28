package Everything::Random;

use strict;
use warnings;
use parent 'Exporter';

our @EXPORT_OK = qw(random_bytes random_hex);

=head1 NAME

Everything::Random - random values nobody can guess

=head1 DESCRIPTION

Use these, not rand, for anything that has to be unguessable: salts, the tokens in emailed links, private file
names. They read the kernel's generator, and die rather than return fewer or weaker bytes: there is deliberately
no fallback. t/227 checks the statistical quality of what comes out.

=cut

# Only tests change it, to prove that it fails closed
our $SOURCE = '/dev/urandom';

# $count bytes
sub random_bytes
{
  my ($count) = @_;

  open(my $fh, '<:raw', $SOURCE) or die "random_bytes: cannot open $SOURCE: $!";
  my $got = read($fh, my $bytes, $count);
  close($fh);
  die "random_bytes: short read from $SOURCE\n" unless defined($got) && $got == $count;
  return $bytes;
}

# $count bytes (16 unless told: 128 bits) as lowercase hex
sub random_hex
{
  my ($count) = @_;
  return unpack('H*', random_bytes($count || 16));
}

1;
