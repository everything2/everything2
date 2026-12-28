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
use Everything::Application;
use Everything::API::messages;
use JSON;
use Data::Dumper;
use TestSeed;

# Suppress expected warnings
$SIG{__WARN__} = sub {
	my $warning = shift;
	warn $warning unless $warning =~ /Could not open log/
	                  || $warning =~ /Use of uninitialized value/;
};

# Initialize Everything
initEverything('development-docker');

ok($DB, "Database connection established");
ok($APP, "Application object created");

#############################################################################
# Test Bot Inbox Permissions
#
# These tests verify that admin/editor users can manage messages in bot inboxes:
# 1. Archive messages in bot inboxes
# 2. Unarchive messages in bot inboxes
# 3. Delete messages in bot inboxes
# 4. Permission checks for bot inbox access
#############################################################################

# A request from a real user
package MockRequest {
    use Moose;
    has 'user' => (is => 'rw');
    has 'cgi' => (is => 'rw');
}

package MockCGI {
    use Moose;
    has '_params' => (is => 'rw', default => sub { {} });
    sub param {
        my ($self, $key, $value) = @_;
        return $self->_params->{$key} if @_ == 2;
        $self->_params->{$key} = $value if @_ == 3;
        return undef;
    }
}

package main;

# Get Virgil bot user (used for testing because genericdocs is in e2docs group)
# The 'bot inboxes' setting requires 'e2docs' group for Virgil access
my $bot_user = $DB->getNode("Virgil", "user");
ok($bot_user, "Got Virgil bot user");

# root, an admin
my $root_node_data = $DB->getNodeById(113);
my $admin_user = $APP->get_blessed_node($root_node_data);
ok($admin_user->is_admin, "root is an admin");

# An editor who is in the e2docs group too, so can use the Virgil inbox
my $e2docs = $DB->getNode("E2Docs", "usergroup");
my $editors = $DB->getNode("Content Editors", "usergroup");
my $editor_row = TestSeed::make_user($DB, $APP, label => 'botinbox');
$DB->insertIntoNodegroup($_, -1, $editor_row) for $e2docs, $editors;
END {
    if ($DB && $editor_row) {
        $DB->removeFromNodegroup($_, $editor_row, -1) for $e2docs, $editors;
        TestSeed::cleanup($DB);
    }
}
my $editor_user = $APP->get_blessed_node($editor_row);
ok($editor_user->is_editor && !$editor_user->is_admin && $editor_user->has_role($e2docs), "an editor in e2docs");

# Create test message for bot
my $insert_ok = $DB->sqlInsert("message", {
    for_user => $bot_user->{node_id},
    author_user => 113,  # from root
    msgtext => "Test message for bot inbox permissions",
    archive => 0,
    '-tstamp' => 'NOW()'
});
ok($insert_ok, "Message insert successful");

my ($message_id) = $DB->sqlSelect('LAST_INSERT_ID()');
ok($message_id, "Got message ID: $message_id");

# Create API instance
my $api = Everything::API::messages->new;

#############################################################################
# Test 1: Admin can archive bot message
#############################################################################
{
    my $request = MockRequest->new(
        user => $admin_user,
        cgi => MockCGI->new()
    );

    # Archive the message
    my ($status, $response) = @{$api->archive($request, $message_id)};
    is($status, 200, "Admin can archive bot inbox message");
    is($response->{id}, $message_id, "Archive returns correct message ID");

    # Verify message is archived
    my $msg = $DB->sqlSelectHashref("*", "message", "message_id=$message_id");
    is($msg->{archive}, 1, "Message is marked as archived in database");
}

#############################################################################
# Test 2: Admin can unarchive bot message
#############################################################################
{
    my $request = MockRequest->new(
        user => $admin_user,
        cgi => MockCGI->new()
    );

    # Unarchive the message
    my ($status, $response) = @{$api->unarchive($request, $message_id)};
    is($status, 200, "Admin can unarchive bot inbox message");
    is($response->{id}, $message_id, "Unarchive returns correct message ID");

    # Verify message is unarchived
    my $msg = $DB->sqlSelectHashref("*", "message", "message_id=$message_id");
    is($msg->{archive}, 0, "Message is marked as unarchived in database");
}

#############################################################################
# Test 3: Editor with permission can archive bot message
#############################################################################
{
    my $request = MockRequest->new(
        user => $editor_user,
        cgi => MockCGI->new()
    );

    # Archive the message
    my ($status, $response) = @{$api->archive($request, $message_id)};
    is($status, 200, "Editor can archive bot inbox message (in the inbox's group)");
    is($response->{id}, $message_id, "Archive returns correct message ID");
}

#############################################################################
# Test 4: Admin can delete bot message
#############################################################################
{
    my $request = MockRequest->new(
        user => $admin_user,
        cgi => MockCGI->new()
    );

    # Delete the message
    my ($status, $response) = @{$api->delete($request, $message_id)};
    is($status, 200, "Admin can delete bot inbox message");

    # Verify message is deleted
    my $msg = $DB->sqlSelectHashref("*", "message", "message_id=$message_id");
    ok(!$msg, "Message is deleted from database");
}

#############################################################################
# Test 5: Non-editor user cannot access bot inbox operations
#############################################################################
{
    # Create test message for bot
    my $insert_ok2 = $DB->sqlInsert("message", {
        for_user => $bot_user->{node_id},
        author_user => 113,
        msgtext => "Test message for permission check",
        archive => 0,
        '-tstamp' => 'NOW()'
    });
    my ($test_msg_id) = $DB->sqlSelect('LAST_INSERT_ID()');

    # Create regular user (not editor, not admin)
    my $regular_user_node_data = $DB->getNode("e2e_user", "user");
    my $regular_user = $APP->get_blessed_node($regular_user_node_data);
    ok($regular_user, "Got regular user");
    ok(!$regular_user->is_admin, "Regular user is not admin");
    ok(!$regular_user->is_editor, "Regular user is not editor");

    my $request = MockRequest->new(
        user => $regular_user,
        cgi => MockCGI->new()
    );

    # Try to archive - should fail
    my ($status, $response) = @{$api->archive($request, $test_msg_id)};
    is($status, 403, "Regular user cannot archive bot inbox message");

    # Clean up
    $DB->sqlDelete("message", "message_id=$test_msg_id");
}

#############################################################################
# Clean up
#############################################################################
done_testing();
