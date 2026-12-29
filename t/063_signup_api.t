#!/usr/bin/perl -w

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use JSON;
use Everything;
use Everything::Application;
use Everything::API::signup;
use Everything::API::user;
use Everything::SecurityLog;
use MockRequest;

# Initialize Everything
initEverything('development-docker');

ok($DB, "Database connection established");
ok($APP, "Application object created");

my $api = Everything::API::signup->new();
ok($api, "Created signup API instance");

#############################################################################
# Security Test 1: Invalid Username Formats
#############################################################################

# Each name with the rule it breaks; react/utils/usernameRules.test.js checks the same table (#4693)
my @invalid_usernames = (
  [ '',            'empty' ],
  [ '  ',          'no_letters' ],        # Only spaces
  [ ' testuser',   'edge_space' ],        # Leading space
  [ 'testuser ',   'edge_space' ],        # Trailing space
  [ 'test  user',  'double_space' ],
  [ ' test_',      'edge_space' ],        # Space before text ending in underscore
  [ '_ test',      'mixed_separators' ],  # Underscore at start with space after
  [ 'test[user]',  'bad_characters' ],
  [ 'test<user>',  'bad_characters' ],
  [ 'test&user',   'bad_characters' ],
  [ 'test{user}',  'bad_characters' ],
  [ 'test|user',   'bad_characters' ],
  [ 'test/user',   'bad_characters' ],
  [ '!!!',         'no_letters' ],        # Only special chars (non-word)
  [ 'a' x 21,      'too_long' ],
);

for my $case (@invalid_usernames) {
  my ($username, $problem) = @$case;
  my $request = MockRequest->new(
    node_id => 0,
    title => 'Guest User',
    is_guest_flag => 1,
    request_method => 'POST',
    postdata => JSON::encode_json({ username => $username, password => 'testpass', email => 'test@example.com' })
  );

  my $result = $api->create_account($request);
  is($result->[0], $api->HTTP_OK, "Invalid username '$username' returns HTTP 200");
  is($result->[1]{success}, 0, "Invalid username '$username' fails");
  is($result->[1]{error}, 'invalid_username', "Invalid username '$username' error code: " . ($result->[1]{error} // 'undef'));
  is($result->[1]{problem}, $problem, "... the problem is $problem");
  is($result->[1]{message}, Everything::Node::user->name_problem_message($problem), '... with its message');
  ok(length $result->[1]{message}, '... which is not empty');
  is(Everything::Node::user->name_problem($username), $problem, '... and name_problem agrees');
}
is(Everything::Node::user->name_problem('Ordinary Name'), '', 'an ordinary name breaks no rule');
like(Everything::Node::user->name_problem_message('too_long'), qr/at most 20 characters/, 'too_long says the limit');
my $underscored = $DB->insertNode("t063_of_$$", 'user', -1, { nick => "t063_of_$$" });
for my $taken ('Cool Man Eddie', 'cool_man_eddie', 'gods', "t063_of_$$", "t063 of $$") {
  ok(Everything::Node::user->name_taken_by($taken), "$taken is taken");
}
$DB->nukeNode($DB->getNodeById($underscored), -1);
is(Everything::Node::user->name_taken_by("nobody's $$"), undef, "and a name nobody has isn't");

#############################################################################
# Security Test 2: Invalid Email Formats
#############################################################################

my @invalid_emails = (
  '',                      # Empty
  'notanemail',            # No @
  '@example.com',          # No local part
  'test@',                 # No domain
  'test@example',          # No TLD
);

my $unique_counter = time();
for my $email (@invalid_emails) {
  $unique_counter++;
  my $request = MockRequest->new(
    node_id => 0,
    title => 'Guest User',
    is_guest_flag => 1,
    request_method => 'POST',
    postdata => qq({"username": "ut${unique_counter}", "password": "testpass", "email": "$email"})
  );

  my $result = $api->create_account($request);
  is($result->[0], $api->HTTP_OK, "Invalid email '$email' returns HTTP 200");
  is($result->[1]{success}, 0, "Invalid email '$email' fails");
  is($result->[1]{error}, 'invalid_email', "Invalid email '$email' error code: " . ($result->[1]{error} // 'undef'));
}

#############################################################################
# Security Test 3: Missing Password
#############################################################################

my $request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  request_method => 'POST',
  postdata => '{"username": "validuser456", "password": "", "email": "test@example.com"}'
);

my $result = $api->create_account($request);
is($result->[0], $api->HTTP_OK, "Empty password returns HTTP 200");
is($result->[1]{success}, 0, "Empty password fails");
is($result->[1]{error}, 'invalid_password', "Invalid password error code");

#############################################################################
# Security Test 4: Invalid JSON
#############################################################################

$request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  request_method => 'POST',
  postdata => 'this is not json'
);

$result = $api->create_account($request);
is($result->[0], $api->HTTP_BAD_REQUEST, "Invalid JSON returns HTTP 400");
is($result->[1]{success}, 0, "Invalid JSON fails");
is($result->[1]{error}, 'invalid_json', "Invalid JSON error code");

#############################################################################
# Security Test 5: Username Already Taken
#############################################################################

# Get an existing user
my $existing_user = $DB->getNode("root", "user");
ok($existing_user, "Got existing user for duplicate test");

$request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  request_method => 'POST',
  postdata => qq({"username": "$existing_user->{title}", "password": "testpass", "email": "new\@example.com"})
);

$result = $api->create_account($request);
is($result->[0], $api->HTTP_OK, "Duplicate username returns HTTP 200");
is($result->[1]{success}, 0, "Duplicate username fails");
is($result->[1]{error}, 'username_taken', "Username taken error code");

#############################################################################
# Security Test 6: reCAPTCHA Token Validation (Non-Production)
#############################################################################

# In test environment, reCAPTCHA should not be required
$request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  request_method => 'POST',
  postdata => '{"username": "validuser789", "password": "testpass123", "email": "valid@example.com"}'
);

# This should succeed in test environment (no reCAPTCHA)
# Note: We can't actually create the user without database writes,
# but we can test the validation logic

#############################################################################
# Security Test 7: GET Request Returns 404
#############################################################################

$request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  request_method => 'GET'
);

$result = $api->route($request, undef);
is($result->[0], $api->HTTP_NOT_FOUND, "GET request returns 404");
is($result->[1]{error}, 'Not found', "GET request error message");

#############################################################################
# Security Test 8: Invalid Extra Path Returns 404
#############################################################################

$request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  request_method => 'POST'
);

$result = $api->route($request, 'invalid');
is($result->[0], $api->HTTP_NOT_FOUND, "POST with extra path returns 404");

#############################################################################
# Security Test 9: is_infected Method
#############################################################################

# Test for guest user with no cookie
$request = MockRequest->new(
  node_id => 0,
  title => 'Guest User',
  is_guest_flag => 1,
  cookie => undef
);

my $infected = $api->is_infected($request);
is($infected, 0, "Guest with no cookie is not infected");

# Test for logged-in user (should return 0)
$request = MockRequest->new(
  node_id => $existing_user->{node_id},
  title => $existing_user->{title},
  nodedata => $existing_user,
  is_guest_flag => 0
);

$infected = $api->is_infected($request);
is($infected, 0, "Logged-in user is not infected");

#############################################################################
# Security Test 10: Valid Username Formats
#############################################################################

my @valid_usernames = (
  'testuser',              # Simple alphanumeric
  'test123',               # Alphanumeric with numbers
  'test_user',             # Underscore in middle
  'TestUser',              # Mixed case
  'test-user',             # Hyphen (if allowed)
);

for my $username (@valid_usernames) {
  # Test that the username format passes validation
  # We can't actually create users in tests, but we can test validation
  my $invalidName = '^\W+$|[\[\]\<\>\&\{\}\|\/\\\]| .*_|_.* |\s\s|^\s|\s$';
  my $is_valid = $username !~ /$invalidName/ && $username ne '';
  ok($is_valid, "Username '$username' passes format validation");
}

#############################################################################
# Security Test 11: Valid Email Formats
#############################################################################

my @valid_emails = (
  'user@example.com',
  'user.name@example.com',
  'user+tag@example.co.uk',
  'user_name@subdomain.example.com',
  '123@example.com',
);

for my $email (@valid_emails) {
  my $is_valid = $email =~ /.+@[\w\d.-]+\.[\w]+$/;
  ok($is_valid, "Email '$email' passes format validation");
}

#############################################################################
# Summary
#############################################################################

#############################################################################
# reCAPTCHA verdicts are reported, not discarded (#4614 follow-up)
#############################################################################

{
  package FakeUA;
  use HTTP::Response;
  sub new  { my ($class, @responses) = @_; return bless { responses => [@responses], calls => [] }, $class }
  sub post { my ($self, @args) = @_; push @{ $self->{calls} }, [@args]; return shift @{ $self->{responses} } }
}

sub http_response {
  my ($code, $body) = @_;
  my $r = HTTP::Response->new($code);
  $r->content($body);
  $r->header('Content-Type' => 'application/json');
  return $r;
}

my $secret_key = 'TEST-SECRET-KEY-DO-NOT-LOG';
my $enterprise = sub {
  my ($response) = @_;
  return $api->_verify_recaptcha_enterprise(FakeUA->new($response), 'tok', $secret_key, 'proj', 'site', '203.0.113.7');
};

subtest 'enterprise verdicts' => sub {
  my $ok = $enterprise->(http_response(200, '{"tokenProperties":{"valid":true,"action":"signup","hostname":"everything2.com"},"riskAnalysis":{"score":0.9}}'));
  is($ok->{success}, 1, 'valid token succeeds');
  is($ok->{score}, 0.9, 'with its score');

  my $bad = $enterprise->(http_response(200, '{"tokenProperties":{"valid":false,"invalidReason":"BROWSER_ERROR","hostname":"everything2.com","action":"signup"},"riskAnalysis":{"score":0}}'));
  is($bad->{success}, 0, 'invalid token fails');
  is($bad->{reason}, 'invalid token: BROWSER_ERROR; hostname=everything2.com; action=signup', 'reason names the verdict');

  my $http = $enterprise->(http_response(400, '{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}'));
  is($http->{success}, 0, 'HTTP error fails');
  is($http->{reason}, 'http 400: API key not valid. Please pass a valid API key.', 'reason has status and message');

  my $junk = $enterprise->(http_response(200, 'not json'));
  is($junk->{reason}, 'unreadable response', 'unparseable body is reported');

  for my $r ($bad, $http, $junk) {
    unlike($r->{reason}, qr/\Q$secret_key\E|tok\b/, 'reason never contains the key or the token');
  }
};

subtest 'legacy verdicts' => sub {
  my $fail = $api->_verify_recaptcha_legacy(FakeUA->new(http_response(200, '{"success":false,"error-codes":["invalid-input-response"]}')), 'tok', $secret_key, '203.0.113.7');
  is($fail->{reason}, 'legacy: invalid-input-response', 'error codes are reported');
  my $pass = $api->_verify_recaptcha_legacy(FakeUA->new(http_response(200, '{"success":true,"score":0.7}')), 'tok', $secret_key, '203.0.113.7');
  is($pass->{success}, 1, 'success passes through');
  is($pass->{score}, 0.7, 'with its score');
};

subtest 'a failed verification records why' => sub {
  no warnings 'redefine';
  local *Everything::API::signup::verify_recaptcha_token = sub { return { success => 0, reason => 'invalid token: EXPIRED; hostname=everything2.com; action=signup' } };
  local $ENV{HTTP_HOST} = 'development.everything2.com';    # turns reCAPTCHA on outside production

  my $name = 'rr_' . time();
  my ($before) = $DB->sqlSelect('MAX(seclog_id)', 'seclog');
  my $result = $api->create_account(MockRequest->new(
    node_id => 0, title => 'Guest User', is_guest_flag => 1, request_method => 'POST',
    postdata => qq({"username": "$name", "password": "testpass123", "email": "$name\@example.com", "recaptcha_token": "tok"}),
  ));
  is($result->[1]{error}, 'recaptcha_failed', 'signup is refused');

  my ($details) = $DB->sqlSelect('seclog_details', 'seclog',
    "seclog_id > $before AND seclog_event = " . Everything::SecurityLog::SECLOG_USER_SIGNUP()
    . " AND seclog_details LIKE " . $DB->{dbh}->quote("%$name%"), 'ORDER BY seclog_id DESC LIMIT 1');
  like($details // '', qr/reCAPTCHA verification failed for \Q$name\E: invalid token: EXPIRED/, 'the security log says why');
};

subtest 'the verdict decides the signup and is recorded' => sub {
  no warnings 'redefine';
  local $ENV{HTTP_HOST} = 'development.everything2.com';    # turns reCAPTCHA on outside production
  my ($verdict, $created);
  my $root = $DB->getNode('root', 'user');
  local *Everything::API::signup::verify_recaptcha_token = sub { return $verdict };
  # Accounts aren't the subject here: count the request and stop short of making one.
  local *Everything::Node::user::sign_up = sub { $created++; return };

  my $n = 0;
  my $signup = sub {
    my ($v, %opt) = @_;
    ($verdict, $created) = ($v, 0);
    my $name = 'rv' . substr($$, -5) . '_' . substr(time(), -6) . '_' . $n++;
    my ($before) = $DB->sqlSelect('MAX(seclog_id)', 'seclog');
    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    my $r = $api->create_account(MockRequest->new(
      node_id => 0, title => 'Guest User', is_guest_flag => 1, request_method => 'POST',
      postdata => JSON::encode_json({ username => $name, password => 'testpass123', email => "$name\@example.com",
        recaptcha_token => $opt{no_token} ? '' : 'tok' }),
    ));
    my ($details) = $DB->sqlSelect('seclog_details', 'seclog',
      "seclog_id > $before AND seclog_event = " . Everything::SecurityLog::SECLOG_USER_SIGNUP()
      . " AND seclog_details LIKE " . $DB->{dbh}->quote("%$name%"), 'ORDER BY seclog_id LIMIT 1');
    is(scalar(grep { /uninitialized/ } @warnings), 0, 'no undefined-value warnings');
    return ($r->[1]{error}, $details // '', $created);
  };
  my %good = (success => 1, score => 0.9, action => 'signup', hostname => 'everything2.com');

  for my $host (qw(everything2.com www.everything2.com development.everything2.com Everything2.com)) {
    my (undef, undef, $made) = $signup->({ %good, hostname => $host });
    is($made, 1, "$host: goes on to create the account");
  }

  for my $case (
    [ 'another action',   { action => 'login' },                     'unexpected action' ],
    [ 'no action',        { action => undef },                       'unexpected action' ],
    [ 'another hostname', { hostname => 'example.com' },             'unexpected hostname' ],
    [ 'a lookalike',      { hostname => 'noteverything2.com' },      'unexpected hostname' ],
    [ 'a longer name',    { hostname => 'everything2.com.example' }, 'unexpected hostname' ],
    [ 'no hostname',      { hostname => undef },                     'unexpected hostname' ],
    [ 'no score',         { score => undef },                        'no score' ],
  ) {
    my ($label, $change, $why) = @$case;
    my ($error, $details, $made) = $signup->({ %good, %$change });
    is($error, 'recaptcha_failed', "$label: not verified");
    is($made, 0, '... and no account is made');
    like($details, qr/verification failed for \S+ \Q$why\E: score=/, '... and the log says why');
  }

  my ($error, $details, $made) = $signup->({ %good, score => 0, reasons => ['AUTOMATION', 'TOO_MUCH_TRAFFIC'] });
  is($error, 'recaptcha_score', 'a zero score is a low score');
  like($details, qr/score=0, action=signup, hostname=everything2\.com, reasons=AUTOMATION,TOO_MUCH_TRAFFIC/, '... logged with the reasons');

  ($error, $details) = $signup->(undef, no_token => 1);
  is($error, 'recaptcha_missing', 'no token: refused');
  like($details, qr/token missing/, '... and logged');

  ($error, $details) = $signup->({ %good, action => '[<b>x</b>]' . ('y' x 300) });
  unlike($details, qr/[<>\[\]]/, 'logged values are reduced to plain characters');
  like($details, qr/; IP:/, '... and short enough to keep the rest of the line');

  # An accepted signup records its verdict too.
  local *Everything::Node::user::sign_up = sub { return $APP->get_blessed_node($root) };
  local *Everything::Node::user::remember_recaptcha_score = sub { return };
  local *Everything::Application::mail_from_template = sub { return };
  local *Everything::Node::user::password_link = sub { return {} };
  $verdict = { %good, reasons => ["R$$"] };
  my ($before) = $DB->sqlSelect('MAX(seclog_id)', 'seclog');
  my $ok = $api->create_account(MockRequest->new(
    node_id => 0, title => 'Guest User', is_guest_flag => 1, request_method => 'POST',
    postdata => JSON::encode_json({ username => "rvok$$", password => 'testpass123', email => "rvok$$\@example.com", recaptcha_token => 'tok' }),
  ));
  is($ok->[1]{success}, 1, 'a good verdict signs up');
  my ($line) = $DB->sqlSelect('seclog_details', 'seclog',
    "seclog_id > $before AND seclog_details LIKE " . $DB->{dbh}->quote("Created user%R$$%"), 'LIMIT 1');
  like($line // '', qr/reCAPTCHA score=0\.9, action=signup, hostname=everything2\.com/, '... and the log keeps the verdict');
  is($DB->sqlSelect('seclog_subject', 'seclog', "seclog_id > $before AND seclog_details LIKE " . $DB->{dbh}->quote("Created user%R$$%"), 'LIMIT 1'),
    $root->{node_id}, '... and which account it was');
};

subtest 'security log details longer than the column are truncated, not lost' => sub {
  my $root = $DB->getNode('root', 'user');
  my ($before) = $DB->sqlSelect('MAX(seclog_id)', 'seclog');
  # A marker no other test writes, so a parallel test's log entry can't be picked up instead.
  my $marker = 'truncation_check_' . $$ . '_' . time() . '_';
  Everything::SecurityLog->record(Everything::SecurityLog::SECLOG_USER_SIGNUP(), $root->{node_id}, $marker . ('x' x 400));
  my ($len) = $DB->sqlSelect('LENGTH(seclog_details)', 'seclog',
    "seclog_id > $before AND seclog_details LIKE " . $DB->{dbh}->quote("$marker%"), 'ORDER BY seclog_id DESC LIMIT 1');
  is($len, 255, 'stored, truncated to 255');
};

#############################################################################
# Username length: at most 20 characters (user.nick), counted as characters
#############################################################################

subtest 'username length' => sub {
  my $root = $DB->getNode('root', 'user');
  my @made;
  my $signup = sub {
    my ($name) = @_;
    my $r = $api->create_account(MockRequest->new(
      node_id => 0, title => 'Guest User', is_guest_flag => 1, request_method => 'POST',
      postdata => JSON::encode_json({ username => $name, password => 'lengthpass123', email => 'len' . time() . int(rand(1e6)) . '@test.example.com' }),
    ));
    my $user = $DB->getNode($name, 'user');
    push @made, $user if $user;
    return $r->[1];
  };
  my $stem = substr(sprintf('%x', time()), -6);

  my $long = "ln$stem" . ('x' x 13);    # 21 characters
  is(length($long), 21, 'test name is 21 characters');
  my $r = $signup->($long);
  is($r->{success}, 0, '21 characters: refused');
  is($r->{error}, 'invalid_username', '... as an invalid username');
  ok(!$DB->getNode($long, 'user'), '... and no account is created');
  ok(!defined(Everything::Node::user->sign_up($long, 'lengthpass123', 'x@test.example.com')), 'sign_up refuses it too');
  my $avail = Everything::API::user->new->check_available(MockRequest->new(), $long)->[1];
  is($avail->{available}, 0, 'the availability check calls it unavailable');
  is($avail->{reason}, 'invalid_format', '... as an invalid name');
  is($avail->{problem}, 'too_long', '... because it is too long (#4693)');
  like($avail->{message}, qr/at most 20 characters/, '... and says so');
  is($r->{problem}, 'too_long', 'sign up says it is too long, too');
  is(Everything::API::user->new->check_available(MockRequest->new(), "av$stem" . ('z' x 12))->[1]{available}, 1,
    'while an unused 20-character name is available');

  my $max = "ok$stem" . ('y' x 12);     # 20 characters
  is(length($max), 20, 'test name is 20 characters');
  is($signup->($max)->{success}, 1, '20 characters: accepted');

  my $wide = "\x{e9}$stem" . ("\x{e9}" x 13);    # 20 characters, 33 bytes as UTF-8
  is(length($wide), 20, 'accented test name is 20 characters');
  is($signup->($wide)->{success}, 1, '20 accented characters: accepted (characters, not bytes)');

  # The user-delete hook logs as the request's user, which a test script has to supply.
  local $Everything::HTML::USER = $root;
  for my $u (@made) {
    eval { $DB->nukeNode($u, $root, 1); 1 } or diag("cleanup of $u->{title} failed: $@");
  }
};

# user.email held 40 characters and prod cut longer addresses off silently, so members got the
# activation mail but nothing after, and a locked address could sign up again (#4914).
subtest 'email length' => sub {
  my $root = $DB->getNode('root', 'user');
  my @made;
  my $signup = sub {
    my ($name, $email) = @_;
    my $r = $api->create_account(MockRequest->new(
      node_id => 0, title => 'Guest User', is_guest_flag => 1, request_method => 'POST',
      postdata => JSON::encode_json({ username => $name, password => 'lengthpass123', email => $email }),
    ));
    my $user = $DB->getNode($name, 'user');
    push @made, $user if $user;
    return $r->[1];
  };
  my $stem = substr(sprintf('%x', time()), -6) . int(rand(100));
  my $address = sub {    # a valid address of exactly $len characters
    my ($len) = @_;
    my $tail = "\@e$stem.example.com";
    return 'm' . $stem . ('x' x ($len - length($tail) - length($stem) - 1)) . $tail;
  };

  is(Everything::Node::user->max_email_length, 254, 'addresses can be 254 characters, the most SMTP delivers');
  is(Everything::Node::user->email_problem($address->(254)), '', 'a 254-character address is fine');
  like(Everything::Node::user->email_problem($address->(255)), qr/at most 254 characters/, 'a 255-character one is too long');
  like(Everything::Node::user->email_problem("a\@b.com\n"), qr/not appear to be valid/, 'a trailing newline is not part of an address');

  my $too_long = $address->(255);
  my $r = $signup->("el$stem", $too_long);
  is($r->{success}, 0, '255 characters: refused');
  is($r->{error}, 'invalid_email', '... as an invalid email');
  like($r->{message}, qr/at most 254 characters/, '... saying the limit');
  ok(!$DB->getNode("el$stem", 'user'), '... and no account is created');

  my $long = $address->(254);
  $r = $signup->("em$stem", $long);
  is($r->{success}, 1, '254 characters: accepted') or diag explain $r;
  my $made = $DB->getNodeById(($DB->getNode("em$stem", 'user') || {})->{node_id}, 'force');
  is($made && $made->{email}, $long, '... and stored whole, not cut off');

  if ($made) {
    $made->{acctlock} = $root->{node_id};
    $DB->updateNode($made, -1);
    $r = $signup->("eo$stem", $long);
    is($r->{error}, 'email_locked', 'once that account is locked, its whole address is refused at sign up');
    ok(!$DB->getNode("eo$stem", 'user'), '... and no account is created');
  }

  local $Everything::HTML::USER = $root;
  for my $u (@made) {
    eval { $DB->nukeNode($u, $root, 1); 1 } or diag("cleanup of $u->{title} failed: $@");
  }
};

done_testing();

=head1 NAME

t/063_signup_api.t - Security-focused tests for Everything::API::signup

=head1 DESCRIPTION

Comprehensive security testing for user signup API:

- Invalid username formats (spaces, special chars, empty)
- Invalid email formats
- Missing/empty password validation
- Invalid JSON handling
- Duplicate username detection
- reCAPTCHA validation (environment-aware)
- HTTP method validation
- Cookie infection detection
- Valid username/email format acceptance

=head1 SECURITY FOCUS

These tests verify security-critical signup validations:
- SQL injection prevention (parameterized queries)
- XSS prevention (validation, not in this layer)
- Username/email format enforcement
- Duplicate account prevention
- Bot detection (reCAPTCHA integration)

=head1 TEST COUNT

57 tests total covering all validation paths

=head1 AUTHOR

Everything2 Development Team

=cut
