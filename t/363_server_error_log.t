#!/usr/bin/perl -w
#
# Every 5xx the app returns is logged once, with enough to trace it and nothing private: no query
# string, body or cookies (#4304). What the visitor gets, and what the server does with an
# exception, are unchanged.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use Everything;

initEverything 'everything';

eval { require Everything::ServerErrorLog; 1 } or do { fail('Everything::ServerErrorLog loads'); done_testing(); exit };
my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my @lines;
{
    no warnings 'redefine';
    my $orig = \&Everything::Application::log_server_error;
    *Everything::Application::log_server_error = sub { push @lines, $_[1]; return $orig->(@_) };
}
sub details { return decode_json($_[0] =~ s/^HTTP \d+: //r) }

subtest 'a request that dies in the app' => sub {
    @lines = ();
    no warnings 'redefine';
    local *Everything::APIRouter::dispatcher = sub { die "deliberate failure\n" };
    my $res = $test->request(HTTP::Request::Common::POST(
        '/api/sessions/create?token=sesame',
        'Content-Type'    => 'application/json',
        'Cookie'          => 'userpass=someone%7Copensesame',
        'User-Agent'      => 'Test agent ' . 'x' x 500,
        'X-Forwarded-For' => '192.0.2.7',
        'X-Amzn-Trace-Id' => 'Root=1-abc',
        Content           => '{"passwd": "swordfish"}',
    ));
    is($res->code, 500, 'a 500');
    is(decode_json($res->content)->{error}, 'Internal server error', 'with the usual body');

    is(scalar(@lines), 1, 'logged once');
    like($lines[0], qr/^HTTP 500: \{.*\}\z/, 'on one line');
    my $d = details($lines[0]);
    like(delete $d->{user_agent}, qr/^Test agent x{100,289}\z/, 'with a shortened user agent');
    is_deeply($d, {
        status => 500, cause => 'exception', method => 'POST', path => '/api/sessions/create',
        ip => '192.0.2.7', trace_id => 'Root=1-abc',
    }, 'and what is needed to trace it');
    unlike($lines[0], qr/sesame|swordfish|someone|token|passwd/, 'no query string, cookie or body');
};

subtest 'responses that are not errors of ours' => sub {
    @lines = ();
    is($test->request(HTTP::Request::Common::GET('/health'))->code, 200, 'a 200');
    cmp_ok($test->request(HTTP::Request::Common::GET('/css/no-such-file.css'))->code, '<', 500, 'a missing file');
    is_deeply(\@lines, [], 'are not logged');
};

# The wrapper on its own, around apps that fail in other ways
sub wrapped {
    my ($inner, %env) = @_;
    @lines = ();
    return eval { Everything::ServerErrorLog->wrap($inner)->({ REQUEST_METHOD => 'GET', REQUEST_URI => '/x', %env }) };
}

subtest 'a handler that answers with a 5xx itself' => sub {
    my $res = wrapped(sub { [ 503, [ 'Content-Type' => 'text/plain' ], [ 'busy' ] ] }, REMOTE_ADDR => '192.0.2.8');
    is_deeply($res, [ 503, [ 'Content-Type' => 'text/plain' ], [ 'busy' ] ], 'the response is passed on');
    is_deeply(details($lines[0]), { status => 503, cause => 'returned', method => 'GET', path => '/x', ip => '192.0.2.8' }, 'and logged');
};

subtest 'a streamed response' => sub {
    my $res = wrapped(sub { return sub { $_[0]->([ 502, [], [ 'gone' ] ]) } });
    my $got;
    $res->(sub { $got = $_[0] });
    is_deeply($got, [ 502, [], [ 'gone' ] ], 'is passed on');
    is(details($lines[0])->{status}, 502, 'and logged');
};

subtest 'a request that dies before the app can answer' => sub {
    my $err = { code => 7 };
    wrapped(sub { die $err });
    is($@, $err, 'the same exception reaches the server');
    is(scalar(@lines), 1, 'logged once');

    wrapped(sub { die "bad header\nand more\n" }, REQUEST_URI => "http://host/a\n/b\x{e9}?p=1");
    is($@, "bad header\nand more\n", 'text too');
    my $d = details($lines[0]);
    is($d->{cause}, 'before the app', 'the line says where');
    is($d->{error}, 'bad header', 'and why');
    unlike($lines[0], qr/[^\x20-\x7e]|p=1/, 'in one plain line');
};

subtest 'a problem with the log' => sub {
    no warnings 'redefine';
    local *Everything::Application::log_server_error = sub { die "log is down\n" };
    open(my $saved, '>&', \*STDERR) or die $!;
    close(STDERR); open(STDERR, '>', '/dev/null') or die $!;
    my $res = wrapped(sub { [ 500, [], [ 'oops' ] ] });
    close(STDERR); open(STDERR, '>&', $saved) or die $!;
    is_deeply($res, [ 500, [], [ 'oops' ] ], 'does not change the response');
};

subtest 'the event sent in production has no request details added' => sub {
    my @seen;
    no warnings 'redefine';
    local *Everything::Application::send_cloudwatch_event = sub {
        @seen = ($Everything::HTML::REQUEST, $Everything::HTML::USER, $Everything::HTML::NODE); return;
    };
    local $Everything::HTML::REQUEST = { form => 'fields' };
    wrapped(sub { [ 500, [], [ 'oops' ] ] });
    is_deeply(\@seen, [ undef, undef, undef ], 'the last request is out of its reach');
    is_deeply($Everything::HTML::REQUEST, { form => 'fields' }, 'and back afterwards');
};

done_testing();
