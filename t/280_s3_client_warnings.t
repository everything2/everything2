#!/usr/bin/perl -w
#
# Making an S3 client loads Paws::S3, which warns that it's "not stable" unless
# PAWS_SILENCE_UNSTABLE_WARNINGS is set. The warn handler sends every warning to the error
# log, so the nightly sitemap job logged a false error each run (#4885).

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::S3;

initEverything('everything');

# Dev has no AWS credentials, and Paws stops before loading Paws::S3 without some. Making a
# client doesn't contact AWS, so placeholders are enough.
local $ENV{AWS_ACCESS_KEY_ID}     = 'test-placeholder';
local $ENV{AWS_SECRET_ACCESS_KEY} = 'test-placeholder';

ok( !$INC{'Paws/S3.pm'}, 'Paws::S3 is not loaded yet, so making a client loads it' );

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, $_[0] };
my $s3 = Everything::S3->new('sitemap');

ok( $s3, 'an S3 client for the sitemap bucket' );
ok( $INC{'Paws/S3.pm'}, '... which loaded Paws::S3' );
is_deeply( \@warnings, [], '... without a warning' );
ok( !$ENV{PAWS_SILENCE_UNSTABLE_WARNINGS}, '... and the setting does not outlive it' );

done_testing();
