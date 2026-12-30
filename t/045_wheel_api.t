#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions RequireExtendedFormatting RequireLineBoundaryMatching RequireDotMatchAnything)
## no critic (ValuesAndExpressions ProhibitInterpolationOfLiterals ProhibitMagicNumbers)

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::SecurityLog qw(:events);
use Everything::Application;
use Everything::API::wheel;
use TestSeed;

# Suppress expected warnings throughout the test
$SIG{__WARN__} = sub {
	my $warning = shift;
	warn $warning unless $warning =~ /Could not open log/
	                  || $warning =~ /Use of uninitialized value/;
};

# Initialize Everything
initEverything('development-docker');

ok($DB, "Database connection established");

#############################################################################
# Test Wheel of Surprise API functionality
#
# These tests verify:
# 1. POST /api/wheel/spin - Spin the wheel
# 2. Authorization checks (guest users blocked)
# 3. GP opt-out check
# 4. Minimum GP requirement (5 GP)
# 5. Prize distribution and user updates
#############################################################################

# Dedicated spinner so concurrent tests don't race normaluser1's GP/vars
# (the wheel mutates GP) under prove -j4. #4267
my $test_user = TestSeed::make_user($DB, $APP, label => 'spinner', GP => 100, experience => 1000);
ok($test_user, "Got test user (dedicated)");

# Helper: Create a mock request object
package MockRequest {
    sub new {
        my ($class, %args) = @_;
        return bless \%args, $class;
    }
    sub user { return $_[0]->{user} }
}

# Create API instance
my $api = Everything::API::wheel->new();
ok($api, "Created wheel API instance");

#############################################################################
# Test 1: Guest user cannot spin
#############################################################################
subtest "Guest user blocked" => sub {
    plan tests => 2;

    # Get the actual guest user from database
    my $guest = $DB->getNode('Guest User', 'user');

    my $guest_user = $APP->get_blessed_node($guest);

    my $request = MockRequest->new(user => $guest_user);
    my $response = $api->spin($request);

    is($response->[0], 403, "Returns 403 Forbidden");
    ok($response->[1]->{error} =~ /logged in/, "Error message mentions login requirement");
};

#############################################################################
# Test 2: User with GP opt-out cannot spin
#############################################################################
subtest "GP opt-out user blocked" => sub {
    plan tests => 3;

    # Set test user GP to sufficient amount and enable GP opt-out
    my $original_gp = $test_user->{GP};
    $test_user->{GP} = 100;
    $DB->updateNode($test_user, -1);

    # Set GP opt-out in VARS
    my $vars = Everything::Settings->of($test_user);
    my $original_optout = $vars->{GPoptout};
    $vars->{GPoptout} = 1;
    Everything::Settings->save($test_user, $vars);
    $DB->updateNode($test_user, -1);

    my $user = $APP->get_blessed_node($test_user);

    my $request = MockRequest->new(user => $user);
    my $response = $api->spin($request);

    is($response->[0], 403, "Returns 403 Forbidden");
    ok($response->[1]->{error} =~ /vow of poverty/, "Error mentions vow of poverty");
    is($response->[1]->{success}, 0, "Success is false");

    # Restore original opt-out setting and GP
    $vars->{GPoptout} = $original_optout;
    Everything::Settings->save($test_user, $vars);
    $test_user->{GP} = $original_gp;
    $DB->updateNode($test_user, -1);
};

#############################################################################
# Test 3: User with insufficient GP cannot spin
#############################################################################
subtest "Insufficient GP blocked" => sub {
    plan tests => 3;

    # Set test user GP to insufficient amount
    my $original_gp = $test_user->{GP};
    $test_user->{GP} = 3;  # Less than required 5 GP
    $DB->updateNode($test_user, -1);

    my $user = $APP->get_blessed_node($test_user);

    my $request = MockRequest->new(user => $user);
    my $response = $api->spin($request);

    is($response->[0], 403, "Returns 403 Forbidden");
    ok($response->[1]->{error} =~ /at least 5 GP/, "Error mentions 5 GP requirement");
    is($response->[1]->{success}, 0, "Success is false");

    # Restore original GP
    $test_user->{GP} = $original_gp;
    $DB->updateNode($test_user, -1);
};

#############################################################################
# Test 4: Successful spin
#############################################################################
subtest "Successful spin" => sub {
    plan tests => 9;

    # Give test user sufficient GP
    my $original_gp = $test_user->{GP};
    $test_user->{GP} = 100;
    $DB->updateNode($test_user, -1);

    # Clear any GP opt-out
    my $vars = Everything::Settings->of($test_user);
    delete $vars->{GPoptout};
    Everything::Settings->save($test_user, $vars);
    $DB->updateNode($test_user, -1);

    my $user = $APP->get_blessed_node($test_user);

    my $request = MockRequest->new(user => $user);
    my $response = $api->spin($request);

    is($response->[0], 200, "Returns 200 OK");
    is($response->[1]->{success}, 1, "Success is true");
    ok($response->[1]->{message}, "Has result message");
    ok($response->[1]->{prizeType}, "Has prize type");
    ok(defined $response->[1]->{user}->{GP}, "Returns updated GP");
    ok(defined $response->[1]->{user}->{spinCount}, "Returns spin count");
    ok(defined $response->[1]->{vars}, "Returns VARS data");

    # Verify GP is in reasonable range after spin
    # Spin costs 5 GP, but can win up to 500 GP, so GP could be anywhere from 95-600
    # Note: Can also win exactly 5 GP back (refund), resulting in same GP as before
    ok($response->[1]->{user}->{GP} >= 95 && $response->[1]->{user}->{GP} <= 600,
       "GP is in valid range (95-600) after spin");

    # Check for security log entry (logs to "Wheel of Surprise" superdoc)
    my $wheel_node = $DB->getNode('Wheel of Surprise', 'superdoc');
    SKIP: {
        skip 'Wheel of Surprise superdoc not found', 1 unless $wheel_node;
        my $seclog = $DB->sqlSelectHashref('*', 'seclog',
            "seclog_event = @{[SECLOG_WHEEL_OF_SURPRISE]} AND seclog_user = $test_user->{node_id}",
            'ORDER BY seclog_id DESC LIMIT 1'
        );
        ok($seclog && $seclog->{seclog_details} =~ /spun|won/i, 'Security log entry created for wheel spin');
    }

    # Restore original GP
    $test_user->{GP} = $original_gp;
    $DB->updateNode($test_user, -1);
};

#############################################################################
# Test 5: Spin counter increments
#############################################################################
subtest "Spin counter increments" => sub {
    plan tests => 2;

    # Give test user sufficient GP
    $test_user->{GP} = 100;
    $DB->updateNode($test_user, -1);

    my $vars = Everything::Settings->of($test_user);
    my $original_spin_count = $vars->{spin_wheel} || 0;

    my $user = $APP->get_blessed_node($test_user);

    my $request = MockRequest->new(user => $user);
    my $response = $api->spin($request);

    is($response->[0], 200, "Spin successful");
    is($response->[1]->{user}->{spinCount}, $original_spin_count + 1, "Spin counter incremented");
};

TestSeed::cleanup($DB);

done_testing();
