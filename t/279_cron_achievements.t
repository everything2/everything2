#!/usr/bin/perl -w
#
# The daily achievements cron job (#4866), run the way the cron sidecar runs it: the argv from
# its schedule entry. It awards members seen in the last two days and leaves everyone else for
# later; --all-dry-run reports without awarding. It never changes anyone's last seen time.
#
# Serial in t/run.pl: the job checks every recently seen member, including other tests'.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Cron::Schedule;
use TestSeed;

initEverything('development-docker');

my $entry = Everything::Cron::Schedule->new->entry('achievements');
ok( $entry, 'the achievements job is on the schedule' ) or done_testing(), exit;
is( $entry->{interval}, 86400, '... once a day' );

my $ach = scalar $DB->sqlSelect( 'achievement_id', 'achievement JOIN node ON node_id=achievement_id', "title='experience01000'" );
my $earned = sub { my ($uid) = @_; return scalar $DB->sqlSelect( 'COUNT(*)', 'achieved', "achieved_user=$uid AND achieved_achievement=$ach" ) };
my $seen   = sub { my ($uid) = @_; return scalar $DB->sqlSelect( 'lasttime', 'user', "user_id=$uid" ) };

my $recent_time = $DB->sqlSelect( 'DATE_FORMAT(NOW() - INTERVAL 1 HOUR, "%Y-%m-%d %H:%i:%s")' );
my $recent = TestSeed::make_user( $DB, $APP, label => 'cron-recent', experience => 1000, lasttime => $recent_time )->{node_id};
my $away   = TestSeed::make_user( $DB, $APP, label => 'cron-away', experience => 1000, lasttime => '2026-01-02 03:04:05' )->{node_id};

my $run = sub {
    my @argv = ( @{ $entry->{argv} }, @_ );
    my $out = `@argv 2>&1`;
    is( $? >> 8, 0, "'@_' exits cleanly" ) or diag $out;
    return $out;
};

my $out = $run->('--all-dry-run');
like( $out, qr/Would award \d+ achievements/, 'a dry run over everyone says what it would award' );
like( $out, qr/experience01000\s+[1-9]/, '... including the 1,000 XP achievement' );
is( $earned->($recent) + $earned->($away), 0, '... and awards nothing' );

$out = $run->();
like( $out, qr/Awarded \d+ achievements/, 'the daily run reports what it awarded' );
is( $earned->($recent), 1, 'a member seen in the last two days is awarded' );
is( $earned->($away),   0, 'a member not seen lately is left for later' );
is( $seen->($recent), $recent_time, "the recent member's last seen time is unchanged" );
is( $seen->($away), '2026-01-02 03:04:05', "and the other member's" );

$DB->sqlDelete( 'achieved', "achieved_user IN ($recent, $away)" );
$DB->sqlDelete( 'notified', "user_id IN ($recent, $away)" );
TestSeed::cleanup($DB);

done_testing();
