#!/usr/bin/perl -w

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use Everything::Application;
use Everything::API::client_errors;
use MockRequest;

# Initialize Everything
initEverything('development-docker');

ok($DB, 'Database connection established');
ok($APP, 'Application object created');

my $api = Everything::API::client_errors->new();
ok($api, 'Created client_errors API instance');

#############################################################################
# Test Setup: Get test users
#############################################################################

my $normal_user = $DB->getNode('normaluser1', 'user');
ok($normal_user, 'Got normal user');

my $guest_user = $DB->getNode('guest user', 'user');
ok($guest_user, 'Got guest user');

#############################################################################
# Test: Routes check
#############################################################################

my $routes = $api->routes();
ok($routes, 'Routes defined');
is($routes->{'/'}, 'report_error', 'report_error route exists');

#############################################################################
# Test: Method not allowed (GET)
#############################################################################

subtest 'GET request returns method not allowed' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        request_method => 'GET'
    );

    my $result = $api->report_error($request);
    is($result->[0], $api->HTTP_UNIMPLEMENTED, 'Returns 405 for GET');
    is($result->[1]{error}, 'method_not_allowed', 'Error code is method_not_allowed');
};

#############################################################################
# Test: Invalid JSON
#############################################################################

subtest 'Invalid JSON returns error' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        request_method => 'POST',
        postdata => 'not valid json {'
    );

    my $result = $api->report_error($request);
    is($result->[0], $api->HTTP_BAD_REQUEST, 'Returns 400 for invalid JSON');
    is($result->[1]{error}, 'invalid_json', 'Error code is invalid_json');
};

#############################################################################
# Test: Missing message
#############################################################################

subtest 'Missing message returns error' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        request_method => 'POST',
        postdata => { error_type => 'test', message => '' }
    );

    my $result = $api->report_error($request);
    is($result->[0], $api->HTTP_BAD_REQUEST, 'Returns 400 for missing message');
    is($result->[1]{error}, 'message_required', 'Error code is message_required');
};

#############################################################################
# Test: Successful error report (logged-in user)
#############################################################################

subtest 'Successful error report from logged-in user' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        request_method => 'POST',
        postdata => {
            error_type => 'api_error',
            message => 'Test error from unit test',
            context => {
                url => 'http://localhost/test',
                action => 'unit testing'
            }
        }
    );

    my $result = $api->report_error($request);
    is($result->[0], $api->HTTP_OK, 'Returns 200 for valid error report');
    is($result->[1]{success}, 1, 'Success flag is set');
};

#############################################################################
# Test: Successful error report (guest user)
#############################################################################

subtest 'Successful error report from guest user' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => 0,
        title => 'Guest User',
        is_guest_flag => 1,
        nodedata => $guest_user,
        request_method => 'POST',
        postdata => {
            error_type => 'js_error',
            message => 'Test error from guest',
            stack => 'Error: test\n    at TestFunction (test.js:1:1)'
        }
    );

    my $result = $api->report_error($request);
    is($result->[0], $api->HTTP_OK, 'Returns 200 for guest error report');
    is($result->[1]{success}, 1, 'Success flag is set for guest');
};

#############################################################################
# Test: Long message gets truncated (doesn't error)
#############################################################################

subtest 'Long message is handled gracefully' => sub {
    plan tests => 2;

    my $long_message = 'x' x 5000;  # 5000 chars, should be truncated to 2000
    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        request_method => 'POST',
        postdata => {
            error_type => 'test',
            message => $long_message
        }
    );

    my $result = $api->report_error($request);
    is($result->[0], $api->HTTP_OK, 'Returns 200 for long message');
    is($result->[1]{success}, 1, 'Success flag is set');
};

#############################################################################
# Test: All error types accepted
#############################################################################

subtest 'Different error types accepted' => sub {
    plan tests => 6;

    for my $error_type (qw(api_error js_error network_error)) {
        my $request = MockRequest->new(
            node_id => $normal_user->{node_id},
            title => $normal_user->{title},
            is_guest_flag => 0,
            nodedata => $normal_user,
            request_method => 'POST',
            postdata => {
                error_type => $error_type,
                message => "Test $error_type"
            }
        );

        my $result = $api->report_error($request);
        is($result->[0], $api->HTTP_OK, "Returns 200 for $error_type");
        is($result->[1]{success}, 1, "Success for $error_type");
    }
};

#############################################################################
# Test: Policy reports sent by browsers
#############################################################################

subtest 'Policy reports from browsers' => sub {
    my @logged;
    no warnings 'redefine';
    local *Everything::API::client_errors::_log_to_devlog = sub { push @logged, $_[1]; return };
    local *Everything::API::client_errors::_is_rate_limited = sub { return 0 };

    my $report = sub {
        my (%fields) = @_;
        @logged = ();
        my $result = $api->report_error(MockRequest->new(
            node_id => 0, title => 'Guest User', is_guest_flag => 1, nodedata => $guest_user, request_method => 'POST',
            postdata => { 'csp-report' => { 'effective-directive' => 'script-src-elem', disposition => 'report', %fields } }
        ));
        is_deeply($result, [$api->HTTP_OK, { success => 1 }], 'accepted');
        return $logged[0];
    };

    my $entry = $report->('blocked-uri' => 'https://cse.google.com/cse.js?cx=1', 'document-uri' => 'https://everything2.com/title/x?token=abc');
    is($entry->{error_type}, 'policy_violation', 'logged as a policy violation');
    is($entry->{message}, 'script-src-elem: https://cse.google.com/cse.js', 'with the directive and what it stopped');
    is($entry->{context}{url}, 'https://everything2.com/title/x', 'and the page, without its query string');

    is($report->('blocked-uri' => 'inline', 'document-uri' => $_), undef, "a blank frame's is dropped ($_)") for qw(about about:blank about:srcdoc);
    ok($report->('blocked-uri' => 'inline', 'document-uri' => 'https://everything2.com/title/about', 'source-file' => 'about'), 'but not a page of ours');
    is($report->('blocked-uri' => 'chrome-extension://abc/x.js'), undef, 'an extension script is dropped');
    is($report->('blocked-uri' => 'inline', 'source-file' => 'moz-extension'), undef, '... and an inline script from one');
    is($report->('effective-directive' => undef, 'blocked-uri' => { a => 1 })->{message}, 'unknown: unknown', 'odd values are tolerated');
};

subtest 'The build a report came from' => sub {
    my @logged;
    no warnings 'redefine';
    local *Everything::API::client_errors::_log_to_devlog = sub { push @logged, $_[1]; return };
    local *Everything::API::client_errors::_is_rate_limited = sub { return 0 };

    for my $case (
        [ '41e8d0f1616f2fb4f943091e63474b4fa3e0622f', '41e8d0f' ],
        [ '41e8d0f', '41e8d0f' ],
        [ undef, 'unknown' ], [ '', 'unknown' ], [ "41e8d0f\n", 'unknown' ], [ '<b>41e8d0f</b>', 'unknown' ], [ { a => 1 }, 'unknown' ],
    ) {
        my ($sent, $want) = @$case;
        @logged = ();
        $api->report_error(MockRequest->new(
            node_id => 0, title => 'Guest User', is_guest_flag => 1, nodedata => $guest_user, request_method => 'POST',
            postdata => { error_type => 'js_error', message => 'x', page_build_id => $sent }
        ));
        is($logged[0]{page_build_id}, $want, 'the page: ' . ($sent // 'not sent'));
        ok($logged[0]{build_id}, '... and the server');
    }
};

subtest 'Reports from crawlers' => sub {
    my @logged;
    no warnings 'redefine';
    local *Everything::API::client_errors::_log_to_devlog = sub { push @logged, $_[1]; return };
    local *Everything::API::client_errors::_is_rate_limited = sub { return 0 };

    my $logs = sub {
        my ($user_agent, %report) = @_;
        @logged = ();
        my $result = $api->report_error(MockRequest->new(
            node_id => 0, title => 'Guest User', is_guest_flag => 1, nodedata => $guest_user, request_method => 'POST',
            postdata => { error_type => 'js_error', user_agent => $user_agent, %report }
        ));
        is_deeply($result, [$api->HTTP_OK, { success => 1 }], 'accepted');
        return scalar @logged;
    };

    my $chrome  = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36';
    my $chunk   = "Uncaught ChunkLoadError: Loading chunk 6397 failed.\n(error: https://example.com/6397.bundle.js)";
    my @crawler = (
        "$chrome (compatible; meta-externalagent/1.1 (+https://developers.facebook.com/docs/sharing/webmasters/crawler))",
        "$chrome (compatible; meta-webindexer/1.1)",
        'Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko); compatible; ShapBot/0.1.0',
    );
    foreach my $ua (@crawler) {
        is($logs->($ua, message => $chunk), 0, 'a script it did not load is dropped');
        is($logs->($ua, message => 'script-src-elem: inline', error_type => 'policy_violation'), 0, 'and a policy report');
        is($logs->($ua, message => 'TypeError: x is undefined'), 1, 'but any other error is kept');
    }
    is($logs->($chrome, message => $chunk), 1, 'a visitor\'s failed script load is kept');
    is($logs->($chrome, message => 'script-src-elem: inline', error_type => 'policy_violation'), 1, 'and policy report');
};

done_testing();

=head1 NAME

t/086_client_errors_api.t - Tests for Everything::API::client_errors

=head1 DESCRIPTION

Tests for the client-side error reporting API covering:
- Method validation (only POST allowed)
- Input validation (JSON format, required message)
- Guest user access (allowed - guests can report errors)
- Long message handling (truncation)
- Different error types

=head1 AUTHOR

Everything2 Development Team

=cut
