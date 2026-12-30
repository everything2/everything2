package Everything::Assets;

use strict;
use warnings;
use Everything::Globals;

=head1 NAME

Everything::Assets - the addresses of stylesheets, scripts and icons

=head1 DESCRIPTION

In production they're in S3, where F<tools/asset_pipeline.rb> puts them, with copies that are compressed already. In
development they're the site's own files.

=head1 METHODS

=head2 url($file)

  Everything::Assets->url('react/main.bundle.js')
  Everything::Assets->url('1973976.css')
  Everything::Assets->url('static/favicon.ico')

=cut

sub url
{
  my ($class, $file) = @_;
  my $static = $file =~ m{^static/};
  if ($class->CONF->use_local_assets)
  {
    my ($type) = $file =~ /\.(css|js)$/;
    return $static || !$type || $file =~ /react/ ? "/$file" : "/$type/$file";
  }

  $file =~ s{^/?react/}{};
  my $encoding = $static ? undef : $class->encoding;
  return join '/', $class->CONF->assets_location, $encoding // (), $file;
}

=head2 encoding()

Which of the compressed copies this browser takes, since S3 can't choose for itself: C<br>, C<gzip>, or undef for
neither. Brotli is the smallest for every one of our files, and every browser that takes zstd takes it too (#4624).

=cut

sub encoding
{
  my $accepts = $ENV{HTTP_ACCEPT_ENCODING} // '';
  foreach my $encoding (qw(br gzip)) { return $encoding if $accepts =~ /$encoding/ }
  return;
}

1;
