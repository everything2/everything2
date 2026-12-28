#!/usr/bin/perl
# getVars gives the same answer for a blessed Everything::Node as for its node hashref (#4765).
#
# A blessed node keeps its row under NODEDATA, not in its own hash, so a helper that reads
# $node->{field} sees nothing: getVars returned {} for every blessed node.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;

initEverything 'everything';

my %user  = map { $_ => $DB->getNode( $_, 'user' ) } qw(normaluser1);
$user{guest} = $DB->getNodeById( $Everything::CONF->guest_user );
plan skip_all => 'seed users missing' if grep { !$_ } values %user;

my $blessed = sub { $APP->node_by_id( $_[0]->{node_id} ) };

# --- getVars ------------------------------------------------------------------------------
for my $setting ( 'room topics', 'public rooms' ) {
    my $hash = $DB->getNode( $setting, 'setting' );
    my $obj  = $APP->node_by_name( $setting, 'setting' );
    SKIP: {
        skip "no '$setting' setting", 2 unless $hash && $obj;
        my $want = $APP->getVars($hash);
        ok( scalar( keys %$want ), "the '$setting' setting has vars to compare" );
        is_deeply( $APP->getVars($obj), $want, "getVars reads a blessed '$setting' like its hashref" );
    }
}

is_deeply( $APP->getVars( $blessed->( $user{normaluser1} ) ), $APP->getVars( $user{normaluser1} ),
    'getVars reads a blessed user like its hashref' );
is_deeply( $APP->getVars( $user{normaluser1}{node_id} ), $APP->getVars( $user{normaluser1} ),
    'and a node id still works' );
is( $APP->getVars(undef), undef, 'no node gives nothing' );

done_testing();
