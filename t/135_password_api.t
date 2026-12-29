#!/usr/bin/perl -w

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::API::password;
use Everything::SecurityLog;
use MockRequest;
use TestSeed;

# Everything::API::password -- POST /api/password/reset-request. The reset/activation
# flow. This test pins the input-validation gauntlet, all of which returns BEFORE any
# email is sent or token generated, so nothing leaves the process and no user is
# mutated. (The happy path sends real mail, so it is intentionally not exercised here;
# the unknown-user case stops one step short of that.)

initEverything('development-docker');

ok($DB,  'Database connection established');
ok($APP, 'Application object created');

my $api = Everything::API::password->new();
ok($api, 'Created password API instance');

is_deeply($api->routes, { 'reset-request' => 'reset_request' },
    'routes: reset-request -> reset_request');

# Helper: run reset_request with a given POST body.
sub req {
    my (%post) = @_;
    return $api->reset_request(MockRequest->new(postdata => { %post }));
}

# Every validation failure is HTTP 200 with success=0 (E2 API convention).
my @cases = (
    {   name => 'missing who',
        post => {},
        err  => qr/username or email/i,
    },
    {   name => 'missing password',
        post => { who => 'root' },
        err  => qr/enter a new password/i,
    },
    {   name => 'password mismatch',
        post => { who => 'root', password => 'abcdef', passwordConfirm => 'abcdeX' },
        err  => qr/don't match/i,
    },
    {   name => 'password too short',
        post => { who => 'root', password => 'abc', passwordConfirm => 'abc' },
        err  => qr/at least 6 characters/i,
    },
    {   name => 'unknown user',
        post => { who => 'no_such_user_zzz_12345', password => 'abcdef', passwordConfirm => 'abcdef' },
        err  => qr/unknown user or email/i,
    },
);

for my $c (@cases) {
    my $r = req(%{ $c->{post} });
    is($r->[0], $api->HTTP_OK, "$c->{name}: returns HTTP 200");
    is($r->[1]{success}, 0, "$c->{name}: success=0");
    like($r->[1]{error}, $c->{err}, "$c->{name}: correct error message");
}

# Validation order: a too-short password is caught before the unknown-user lookup,
# so a bad-everything request reports the password problem, not the user problem.
my $r = req(who => 'no_such_user_zzz_12345', password => 'ab', passwordConfirm => 'ab');
like($r->[1]{error}, qr/at least 6 characters/i,
    'length is validated before the user lookup');

# --- A valid request: the emailed link uses the configured public host (#4614) ----------
# Under Starman, SERVER_NAME is the listen address (127.0.0.1); the link must not use it.
subtest 'reset link uses the configured public host and the request is logged' => sub {
    my @sent;
    no warnings 'redefine';
    local *Everything::Application::node2mail = sub { my ($this, $to, $mail) = @_; push @sent, { %$mail }; return 'captured' };
    local $ENV{SERVER_NAME} = '127.0.0.1';

    my $user = TestSeed::make_user($DB, $APP, label => 'pwreset', password => 'blah', lasttime => '2026-01-01 00:00:00');
    my ($before) = $DB->sqlSelect('MAX(seclog_id)', 'seclog');
    my $r = req(who => $user->{title}, password => 'abcdef1', passwordConfirm => 'abcdef1');
    is($r->[1]{success}, 1, 'request accepted');
    is(scalar @sent, 1, 'one email built');

    my $host = $Everything::CONF->canonical_web_server;
    my $text = $sent[0]{doctext} // '';
    like($text, qr{https://\Q$host\E/\S*Confirm\+password}, "link points at https://$host/");
    unlike($text, qr{127\.0\.0\.1}, 'no listen address in the email');
    unlike($text, qr{servername|&#171;|«}, 'every placeholder substituted');

    my ($event, $details) = $DB->sqlSelect('seclog_event, seclog_details', 'seclog',
        "seclog_id > $before AND seclog_user = $user->{node_id}", 'ORDER BY seclog_id DESC LIMIT 1');
    is($event, Everything::SecurityLog::SECLOG_ACCOUNT_LINK_REQUEST(), 'the request is written to the security log');
    like($details // '', qr/reset link requested/, 'with a description');
};

subtest 'an account is sent one link every five minutes' => sub {
    my @sent;
    no warnings 'redefine';
    local *Everything::Application::node2mail = sub { push @sent, $_[1]; return 'captured' };

    my ($one, $two) = map { TestSeed::make_user($DB, $APP, label => $_, password => 'blah', lasttime => '2026-01-01 00:00:00') } qw(pwone pwtwo);
    my $ask = sub { my ($who) = @_; return req(who => $who->{title}, password => 'abcdef1', passwordConfirm => 'abcdef1')->[1] };
    my $last_was = sub {
        my ($who, $seconds) = @_;
        $DB->{dbh}->do('UPDATE seclog SET seclog_time = NOW() - INTERVAL ? SECOND WHERE seclog_user = ?', undef, $seconds, $who->{node_id});
    };
    my $lasttime = $DB->sqlSelect('lasttime', 'user', "user_id=$one->{node_id}");

    is($ask->($one)->{success}, 1, 'the first is sent');
    my $again = $ask->($one);
    is($again->{success}, 0, 'a second one straight after is not');
    like($again->{error}, qr/ask for another in 5 minutes/, '  and says when it can be');
    is($ask->($two)->{success}, 1, 'someone else can have theirs');
    is(scalar @sent, 2, 'two emails went out');

    $last_was->($one, 241);
    like($ask->($one)->{error}, qr/another in a minute/, 'four minutes later there is a minute to go');
    $last_was->($one, 301);
    is($ask->($one)->{success}, 1, 'after five it is sent');
    is(scalar @sent, 3, '  by email');

    # Someone else's connection is sending this account a link right now
    $last_was->($one, 301);
    my $other = $DB->{dbh}->clone;
    $other->selectrow_array('SELECT GET_LOCK(?, 0)', undef, "account-link-$one->{node_id}");
    is($ask->($one)->{success}, 0, 'two requests at once send one link');
    $other->selectrow_array('SELECT RELEASE_LOCK(?)', undef, "account-link-$one->{node_id}");
    $other->disconnect;
    is($ask->($one)->{success}, 1, '  and the next can be sent when that is done');
    is($DB->sqlSelect('lasttime', 'user', "user_id=$one->{node_id}"), $lasttime, 'none of it counts as a visit');
};

END { TestSeed::cleanup($DB) if $DB }

done_testing();

=head1 NAME

t/135_password_api.t - Tests for Everything::API::password (reset-request validation)

=cut
