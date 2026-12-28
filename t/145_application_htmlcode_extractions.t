#!/usr/bin/perl -w
#
# Unit tests for the Everything::Application methods extracted from the
# Everything::Delegation::htmlcode holdout (gravatar_md5,
# DateTimeLocal). These pin the behavior the old htmlcode snippets had, so the
# extraction is provably faithful.
#
use strict;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Digest::MD5 qw(md5_hex);
use DateTime;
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

#############################################################################
# DateTimeLocal -- epoch -> "Weekday, Month D, YYYY at HH:MM:SS"
#############################################################################

subtest 'DateTimeLocal' => sub {
    my $epoch = 1700000000;    # fixed reference

    like( $APP->DateTimeLocal( $epoch, 1, {} ),
        qr/^\w+day, \w+ \d+, \d{4} at \d+:\d\d:\d\d$/, 'server-time format' );

    # show_server forces server time -- localTime VARS are ignored.
    is( $APP->DateTimeLocal( $epoch, 1, { localTimeUse => 1, localTimeOffset => 3600 } ),
        $APP->DateTimeLocal( $epoch, 1, {} ),
        'show_server ignores localTime VARS' );

    # localTimeOffset shifts the clock: offset+localTimeUse on $epoch ==
    # server time on $epoch+offset. TZ-agnostic invariant.
    is( $APP->DateTimeLocal( $epoch, 0, { localTimeUse => 1, localTimeOffset => 3600 } ),
        $APP->DateTimeLocal( $epoch + 3600, 1, {} ),
        'localTimeOffset applied == server time at epoch+offset' );

    # localTimeDST adds an hour.
    is( $APP->DateTimeLocal( $epoch, 0, { localTimeUse => 1, localTimeDST => 1 } ),
        $APP->DateTimeLocal( $epoch + 3600, 1, {} ),
        'localTimeDST adds an hour' );

    like( $APP->DateTimeLocal( $epoch, 1, { localTime12hr => 1 } ),
        qr/ (AM|PM)$/, '12-hour mode appends AM/PM' );

    ok( length( $APP->DateTimeLocal( undef, 1, {} ) ) > 0, 'undef use_time falls back to now()' );
};

done_testing();
