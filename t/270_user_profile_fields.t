#!/usr/bin/perl
# A homenode's data carries what the homenode shows its viewer: the account lock line is for
# the staff who see it (editors and chanops), the messaging-forward line is for everyone.
# Through the real routes. Users here are planted.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $root    = $DB->getNode( 'root', 'user' );
my $editors = $DB->getNode( 'Content Editors', 'usergroup' );
my $chanops = $DB->getNode( 'chanops', 'usergroup' );
plan skip_all => 'missing seed nodes' unless $root && $editors && $chanops;

my $locked  = TestSeed::make_user( $DB, $APP, label => 'pf-locked' );
my $alias   = TestSeed::make_user( $DB, $APP, label => 'pf-alias' );
my $member  = TestSeed::make_user( $DB, $APP, label => 'pf-member', password => 'blah' );
my $chanop  = TestSeed::make_user( $DB, $APP, label => 'pf-chanop', password => 'blah' );
my $editor  = TestSeed::make_user( $DB, $APP, label => 'pf-editor', password => 'blah' );
ok( $locked && $alias && $member && $chanop && $editor, 'planted users' );
$DB->insertIntoNodegroup( $chanops, -1, $chanop );
$DB->insertIntoNodegroup( $editors, -1, $editor );
END {
    if ($DB) {
        $DB->removeFromNodegroup( $DB->getNode( 'chanops', 'usergroup' ), $chanop, -1 ) if $chanop;
        $DB->removeFromNodegroup( $DB->getNode( 'Content Editors', 'usergroup' ), $editor, -1 ) if $editor;
        TestSeed::cleanup($DB);
    }
}

for ( [ $locked, acctlock => $root->{node_id} ], [ $alias, message_forward_to => $root->{node_id} ] ) {
    my ( $u, $field, $value ) = @$_;
    my $row = $DB->getNodeById( $u->{node_id}, 'force' );
    $row->{$field} = $value;
    $DB->updateNode( $row, -1 );
}
is( $DB->getNodeById( $locked->{node_id}, 'force' )->{acctlock}, $root->{node_id}, 'one account is locked' );
is( $DB->getNodeById( $alias->{node_id}, 'force' )->{message_forward_to}, $root->{node_id}, 'one forwards its messages' );

sub cookie_for {
    my ($user) = @_;
    return () unless $user;
    my $row = $DB->getNodeById( $user->{node_id}, 'force' );
    return ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}") );
}

# Everything this viewer gets about this user, from each route that serves a homenode's data
sub bodies {
    my ( $viewer, $user ) = @_;
    my $title = uri_escape_utf8( $user->{title} );
    return map { $test->request( HTTP::Request::Common::GET( $_, cookie_for($viewer) ) )->decoded_content // '' }
        "/api/pagestate?node_id=$user->{node_id}", "/api/nodes/$user->{node_id}", "/user/$title";
}

sub has_field {
    my ( $field, @bodies ) = @_;
    return scalar grep { /"\Q$field\E"\s*:/ } @bodies;
}

my @viewers = ( [ 'a guest', undef ], [ 'a member', $member ], [ 'a chanop', $chanop ], [ 'an editor', $editor ] );
my %sees_lock = ( 'a guest' => 0, 'a member' => 0, 'a chanop' => 3, 'an editor' => 3 );

for my $v (@viewers) {
    my ( $label, $viewer ) = @$v;
    is( has_field( 'acctlock', bodies( $viewer, $locked ) ), $sees_lock{$label},
        $sees_lock{$label} ? "$label is shown the account lock" : "$label is not sent the account lock" );
    is( has_field( 'message_forward_to', bodies( $viewer, $alias ) ), 3, "$label is shown the messaging forward" );
}

done_testing();
