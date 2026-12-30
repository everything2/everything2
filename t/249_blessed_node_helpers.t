#!/usr/bin/perl
# Everything::Settings->of gives the same answer for a blessed Everything::Node as for its node hashref (#4765).
#
# A blessed node keeps its row under NODEDATA, not in its own hash, so a helper that reads
# $node->{field} sees nothing: this once gave {} for every blessed node.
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

# --- of ------------------------------------------------------------------------------------
for my $setting ( 'room topics', 'public rooms' ) {
    my $hash = $DB->getNode( $setting, 'setting' );
    my $obj  = $APP->node_by_name( $setting, 'setting' );
    SKIP: {
        skip "no '$setting' setting", 2 unless $hash && $obj;
        my $want = Everything::Settings->of($hash);
        ok( scalar( keys %$want ), "the '$setting' setting has vars to compare" );
        is_deeply( Everything::Settings->of($obj), $want, "reads a blessed '$setting' like its hashref" );
    }
}

is_deeply( Everything::Settings->of( $blessed->( $user{normaluser1} ) ), Everything::Settings->of( $user{normaluser1} ),
    'reads a blessed user like its hashref' );
is_deeply( Everything::Settings->of( $user{normaluser1}{node_id} ), Everything::Settings->of( $user{normaluser1} ),
    'and a node id still works' );
is( Everything::Settings->of(undef), undef, 'no node gives nothing' );

done_testing();
