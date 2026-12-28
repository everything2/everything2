#!/usr/bin/perl -w
#
# Who may enter the chat rooms with rules of their own.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use TestSeed;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB }

my %who = (
    admin   => $DB->getNode( 'e2e_admin',  'user' ),
    editor  => $DB->getNode( 'e2e_editor', 'user' ),
    chanop  => $DB->getNode( 'e2e_chanop', 'user' ),
    newbie  => TestSeed::make_user( $DB, $APP, label => 'newroom' ),
    veteran => TestSeed::make_user( $DB, $APP, label => 'oldroom', experience => 500000, numwriteups => 1000 ),
);
my @names = sort keys %who;

sub may_enter {
    my ($room) = @_;
    return [ grep { Everything::Node::room->new($room)->admits( $APP->get_blessed_node( $who{$_} ) ) } @names ];
}

is_deeply( may_enter( { title => 'Political Asylum' } ), \@names, 'a room with no rule is open' );
is_deeply( may_enter( { title => 'Political Asylum', roomlocked => 1 } ), ['admin'], 'a locked room is for admins' );
is_deeply( may_enter( { title => 'Valhalla' } ), ['admin'], 'Valhalla' );
is_deeply( may_enter( { title => 'Debriefing Room' } ), [qw(admin chanop)], 'Debriefing Room' );
is_deeply( may_enter( { title => 'M-Noder Washroom' } ), [qw(admin veteran)], 'M-Noder Washroom' );
my %nursery = map { $_ => 1 } @{ may_enter( { title => 'Noders Nursery' } ) };
ok( $nursery{$_}, "Noders Nursery: $_" ) for qw(admin editor newbie veteran);

done_testing();
