#!/usr/bin/perl -w

use strict;
use lib qw(/var/libraries/lib/perl5);
use lib qw(/var/everything/ecore);
use Everything;
use Everything::HTML;
use Everything::S3;
use Everything::Sitemap;

initEverything 'everything';

print "In region: ".$Everything::CONF->current_region."\n";
my $s3 = Everything::S3->new("sitemap");
print Everything::Log->line("Starting up");

my $files = Everything::Sitemap->each_file(sub {
  my ($number, $xml) = @_;
  $s3->upload_data("$number.xml", $xml, {"content_type" => "application/xml"})
    or die "FATAL: sitemap batch upload failed for $number.xml\n";
  print Everything::Log->line("Uploaded batch: $number");
});

# Guard: never publish an empty sitemap. No files means the job failed to do its work -- fail loudly
# (non-zero exit -> cron status 'fail') rather than silently overwriting the live index.xml with an
# empty one and reporting success.
die "FATAL: no files -- refusing to publish an empty sitemap\n" unless $files;

$s3->upload_data("index.xml", Everything::Sitemap->index($files), {"content_type" => "application/xml"})
  or die "FATAL: sitemap index upload failed\n";
print Everything::Log->line("Sitemap generation complete: $files batches published");
