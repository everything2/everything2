#!/usr/bin/perl -w

use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);

use Test::More;
use File::Temp qw(tempfile);

# A cron job whose program can't be started is logged and counted as failed (#4655), and loading
# the runner doesn't warn about the lines that do that.

my @warnings;
BEGIN { $SIG{__WARN__} = sub { push @warnings, @_ }; }
use Everything;
use Everything::Cron::Runner;

BEGIN { is( scalar( grep { /unlikely to be reached/ } @warnings ), 0, 'the runner loads without the exec warning' ); }

initEverything('development-docker');

# Keeps the result here instead of writing it to the cron tables
{
    package Local::CronState;
    use Moose;
    extends 'Everything::Cron::State';
    has 'result' => ( is => 'rw' );
    sub mark_started  { return; }
    sub mark_finished { my ( $self, $name, $result ) = @_; $self->result($result); return; }
}

my $state  = Local::CronState->new;
my $runner = Everything::Cron::Runner->new( state => $state );

my ( $fh, $log ) = tempfile( UNLINK => 1 );
open( my $real_stderr, '>&', \*STDERR ) or die $!;
open( STDERR, '>', $log ) or die $!;
$runner->run_job( { name => 'no_such_job', argv => ['/no/such/program'], timeout => 10 } );
open( STDERR, '>&', $real_stderr ) or die $!;

my $said = do { local $/ = undef; <$fh> };
like( $said, qr/\[cron\] exec failed for no_such_job: No such file/, 'says the program could not be started' );
like( $said, qr/no_such_job finished: fail .*\[exit 127\]/,          'the child exits 127' );
is( $state->result, 'fail', 'and the job is recorded as failed' );

done_testing();
