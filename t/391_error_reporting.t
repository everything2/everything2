#!/usr/bin/perl -w
#
# Reporting an error never fails the request or loses the message, however little of the request
# has loaded. A request that can't be read gets an ordinary answer, not a server error (#5000).
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use Everything;
use Everything::HTML;

initEverything 'everything';
my $APP = $Everything::APP;

{
    package t391::Events;
    our @sent;
    sub PutEvents { my ($self, %args) = @_; push @sent, @{ $args{Entries} }; return 1 }
    package t391::Unreadable;
    sub url              { return 'http://localhost/x' }
    sub request_method   { return 'POST' }
    sub truncated_params { die "Invalid boundary\n" }
}

subtest 'what production sends' => sub {
    no warnings 'redefine';
    local *Everything::Configuration::is_production = sub { return 1 };
    local *Paws::service = sub { return bless {}, 't391::Events' };

    my $send = sub {
        @t391::Events::sent = ();
        ok(eval { $APP->send_cloudwatch_event('warning', 'something odd'); 1 }, 'reporting it works') or diag $@;
        return @t391::Events::sent ? decode_json($t391::Events::sent[0]{Detail}) : {};
    };

    local ($Everything::HTML::USER, $Everything::HTML::REQUEST, $Everything::HTML::NODE) = ('', undef, '');
    my $sent = $send->();
    is($sent->{message}, 'something odd', 'before the request has loaded anything');
    ok(!exists $sent->{user}, 'with no user');

    ($Everything::HTML::USER, $Everything::HTML::NODE) = ({ title => 'someone' }, { node_id => 7, title => 'a node' });
    $Everything::HTML::REQUEST = bless {}, 't391::Unreadable';
    $@ = 'the original';
    $sent = $send->();
    is($sent->{message}, 'something odd', 'when the request can\'t be read');
    is($sent->{params}, 'unreadable', 'which it says');
    is_deeply([ @$sent{qw(user url request_method node_id title)} ], [ 'someone', 'http://localhost/x', 'POST', 7, 'a node' ], 'with the rest');
};

my $app = eval { do '/var/everything/app.psgi' };
SKIP: {
    skip "app.psgi unavailable: $@", 1 unless ref $app eq 'CODE';
    require Plack::Test;
    require HTTP::Request;
    # Like Starman, let the body be read again: a PUT's is read once before the form is looked at
    my $test = Plack::Test->create(sub { my ($env) = @_; $env->{'psgix.input.buffered'} = 1; return $app->($env) });
    my $ask = sub {
        my ($method, $path, $type, $body) = @_;
        my $req = HTTP::Request->new($method, "http://localhost$path", [ $type ? ('Content-Type' => $type) : () ], $body // '');
        $req->content_length(length($body // ''));
        return $test->request($req);
    };

    subtest 'requests that can\'t be read' => sub {
        foreach my $type ('multipart/form-data', 'multipart/form-data; boundary=') {
            is($ask->('POST', '/title/no+such+page+391', $type, 'x')->code, $ask->('GET', '/title/no+such+page+391')->code,
                "a form with '$type' gets the page");
        }
        cmp_ok($ask->('POST', '/api/user/upload-image', 'multipart/form-data', 'x')->code, '<', 500, 'and an API its own answer');

        my $form = "--b\r\nContent-Disposition: form-data; name=\"node\"\r\n\r\ntea\r\n--b--\r\n";
        my $env  = { REQUEST_METHOD => 'POST', CONTENT_TYPE => 'multipart/form-data; boundary=b', CONTENT_LENGTH => length $form, QUERY_STRING => 'a=1' };
        require Everything::Request::PlackQuery;
        my $query = sub {
            my (%more) = @_;
            open(my $in, '<', \$form) or die $!;
            return Everything::Request::PlackQuery->new(req => Plack::Request->new({ %$env, 'psgi.input' => $in, %more }));
        };
        is($query->()->param('node'), 'tea', 'a good form is read as before');
        my $bad = $query->(CONTENT_TYPE => 'multipart/form-data');
        is_deeply([ $bad->param ], ['a'], 'a bad one leaves the address\'s own parameters');
        is($bad->upload('file'), undef, 'and no uploads');
        ok(!eval { $query->(CONTENT_LENGTH => 1 + length $form)->param('node'); 1 }, 'one that did not all arrive is still an error');
    };

    subtest 'an API address that doesn\'t exist' => sub {
        my $get = $ask->('GET', '/api/no_such_endpoint_391')->code;
        is($get, 405, 'GET');
        is($ask->($_, '/api/no_such_endpoint_391', 'application/json', '{}')->code, $get, $_) for qw(POST PUT PATCH DELETE);
    };
}

done_testing();
