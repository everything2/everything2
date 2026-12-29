#!/usr/bin/perl -w
#
# Writing the security log: Everything::SecurityLog->record.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;
use Everything::SecurityLog qw(:events);

initEverything 'everything';

ok( $DB,  'DB connected' );

my $root = $DB->getNode( 'root', 'user' );
ok( $root, 'got root user' );

my $marker = 't147-seclog-writer';
my @cleanup;

sub fetch_last {
    my ($details) = @_;
    return $DB->sqlSelectHashref( '*', 'seclog',
        "seclog_details = " . $DB->{dbh}->quote($details),
        'ORDER BY seclog_id DESC LIMIT 1' );
}

subtest 'writes a row from a SECLOG_* event id' => sub {
    my $d  = "$marker basic";
    my $id = Everything::SecurityLog->record( SECLOG_MASSACRE, $root->{node_id}, $d );
    ok( $id, 'returns an inserted seclog_id' );
    push @cleanup, $id if $id;
    my $row = fetch_last($d);
    ok( $row, 'row exists' );
    is( $row->{seclog_user},    $root->{node_id}, 'seclog_user = actor id' );
    is( $row->{seclog_details}, $d,               'details stored verbatim' );
    is( $row->{seclog_event},   SECLOG_MASSACRE,  'seclog_event = the SECLOG_* id' );
};

subtest 'subject node is stored' => sub {
    my $d  = "$marker subject";
    my $id = Everything::SecurityLog->record( SECLOG_WRITEUP_REPARENT, $root->{node_id}, $d, $root->{node_id} );
    ok( $id, 'inserted' );
    push @cleanup, $id if $id;
    my $row = fetch_last($d);
    is( $row->{seclog_event},   SECLOG_WRITEUP_REPARENT, 'event from the SECLOG_* id' );
    is( $row->{seclog_subject}, $root->{node_id},        'seclog_subject = the affected node id' );
};

subtest 'nobody is root' => sub {
    my $d  = "$marker rootuser";
    my $id = Everything::SecurityLog->record( SECLOG_MASSACRE, undef, $d );
    ok( $id, 'inserted' );
    push @cleanup, $id if $id;
    my $row = fetch_last($d);
    is( $row->{seclog_user}, $root->{node_id}, 'actor defaulted to root' );
};

subtest 'node objects do as well as ids' => sub {
    my $d  = "$marker objects";
    my $eddie = $APP->node_by_name( 'Cool Man Eddie', 'user' );
    my $id = Everything::SecurityLog->record( SECLOG_ACCOUNT_LOCK, $APP->node_by_name( 'root', 'user' ), $d, $eddie );
    push @cleanup, $id if $id;
    my $row = fetch_last($d);
    is( $row->{seclog_user},    $root->{node_id}, 'who did it' );
    is( $row->{seclog_subject}, $eddie->node_id,  'and who it was done to' );
};

subtest 'undef event logs nothing' => sub {
    # Other tests log things at the same time, so look for this entry rather than count them all.
    my $id = Everything::SecurityLog->record( undef, $root->{node_id}, "$marker shouldnotappear" );
    is( $id, undef, 'nothing is inserted for undef event' );
    ok( !fetch_last("$marker shouldnotappear"), 'no row with that marker' );
};

# cleanup -- remove anything this test inserted
$DB->sqlDelete( 'seclog', "seclog_id = $_" ) for grep { $_ } @cleanup;
$DB->sqlDelete( 'seclog', "seclog_details LIKE " . $DB->{dbh}->quote("$marker%") );

done_testing();
