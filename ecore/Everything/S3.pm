package Everything::S3;

use strict;
use warnings;
use Everything::AWS;
use Everything::Log;

=head1 NAME

Everything::S3 - the site's own buckets

=head1 SYNOPSIS

  my $s3 = Everything::S3->new('sitemap') or die;
  $s3->upload_data('index.xml', $bytes, { content_type => 'application/xml' });

=head1 METHODS

=head2 new($name)

A bucket by its name in the configuration's C<s3>, or nothing if there's none called that.

=cut

sub new
{
  my ($class, $name) = @_;
  my $config = defined $name ? $Everything::CONF->s3->{$name} : undef;
  return unless $config;
  return bless { bucket => $config->bucket }, $class;
}

=head2 upload_data($key, $bytes, \%properties)

The properties are C<content_type> and C<cache_control>. Returns true if it was stored. If it wasn't, that's a warning,
which production reports, and the caller decides whether to go on.

=cut

sub upload_data
{
  my ($self, $key, $bytes, $properties) = @_;
  my %headers;
  $headers{'Content-Type'}  = $properties->{content_type}  if defined $properties->{content_type};
  $headers{'Cache-Control'} = $properties->{cache_control} if defined $properties->{cache_control};
  return 1 if eval { Everything::AWS->put_object($self->{bucket}, $key, $bytes, \%headers) };
  return $self->_failed(upload_data => $key, $@);
}

=head2 get_key($key)

What's stored there, or nothing, with a warning, if it can't be had.

=cut

sub get_key
{
  my ($self, $key) = @_;
  my $bytes = eval { Everything::AWS->get_object($self->{bucket}, $key) };
  return $bytes if defined $bytes;
  return $self->_failed(get_key => $key, $@);
}

sub _failed
{
  my ($self, $what, $key, $error) = @_;
  chomp $error;
  my $failure = "Everything::S3::$what failed: bucket=$self->{bucket} key=" . ($key // '?') . ": $error";
  Everything::Log->to_file($failure);
  warn "$failure\n";
  return;
}

1;
