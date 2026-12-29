#!/usr/bin/perl -w
#
# The picture the chat feeds give for a member.
#
use strict;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Digest::MD5 qw(md5_hex);
use Everything;
use Everything::Application;

initEverything 'everything';

ok( $DB,  'DB connected' );
ok( $APP, 'Application object' );

#############################################################################
# gravatar_md5 -- what the chat feeds give as a member's picture
#############################################################################

subtest 'gravatar_md5' => sub {
    my $root = $DB->getNode( 'root', 'user' );
    ok( $root, 'got a test user' );

    is( $APP->get_blessed_node($root)->gravatar_md5, md5_hex('root@chat.everything2.com'), 'of an address made from their name' );
};

done_testing();
