#!/usr/bin/perl -w
#
# The calls the site makes to AWS: what's sent for each, signed the way AWS checks, and what happens when one fails.
# Nothing here leaves the machine.

use strict;
use warnings;
use utf8;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON qw(decode_json);
use Time::HiRes ();
use Everything;
use Everything::AWS;
use Everything::API::client_errors;
use Everything::Cron::Runner;
use Everything::Log;
use Everything::Mail;
use Everything::S3;

initEverything 'everything';

my $AWS = 'Everything::AWS';
no warnings qw(redefine once);
local *Everything::Configuration::current_region = sub { return 'us-west-2' };
local *Everything::Configuration::environment    = sub { return 'production' };
delete local @ENV{qw(AWS_CONTAINER_CREDENTIALS_RELATIVE_URI AWS_SESSION_TOKEN)};
local $ENV{AWS_ACCESS_KEY_ID}     = 'AKIDEXAMPLE';
local $ENV{AWS_SECRET_ACCESS_KEY} = 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY';

# What was asked over HTTP, and what to answer: each answer in turn, then the last one again
my (@asked, @answers, $waits);
local *HTTP::Tiny::request = sub {
  my ($http, $method, $url, $args) = @_;
  push @asked, { method => $method, url => $url, headers => $args->{headers} || {}, content => $args->{content} };
  my $answer = @answers > 1 ? shift @answers : $answers[0];
  return { status => 200, content => '{}', success => $answer->{status} && $answer->{status} >= 300 ? '' : 1, %$answer };
};
local *Everything::AWS::_wait = sub { return ++$waits };
my $answering = sub { @asked = (); $waits = 0; @answers = @_ ? @_ : ({}); return };

subtest 'signing' => sub {
  # AWS's own example, with the signature it says this has: "GET Object" in the S3 guide to Signature Version 4
  my %call = (method => 'GET', host => 'examplebucket.s3.amazonaws.com', path => '/test.txt', service => 's3', content => '', time => 1369353600,
    headers => { Range => 'bytes=0-9' }, keys => { id => 'AKIAIOSFODNN7EXAMPLE', secret => 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY' });
  local *Everything::Configuration::current_region = sub { return 'us-east-1' };
  my %plain = $AWS->_signature(%call);
  is($plain{'X-Amz-Date'}, '20130524T000000Z', 'the time');
  is($plain{Authorization}, 'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, '
    . 'Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41', 'is as AWS has it');

  my %with = $AWS->_signature(%call, keys => { %{$call{keys}}, token => 'a/token+==' });
  is($with{'X-Amz-Security-Token'}, 'a/token+==', 'a session token is sent');
  like($with{Authorization}, qr/x-amz-date;x-amz-security-token,/, '... and signed');
  isnt({ $AWS->_signature(%call, content => 'x') }->{Authorization}, $plain{Authorization}, 'other content has another signature');
};

subtest 'a call in JSON' => sub {
  $answering->({ content => '{"FailedEntryCount":0}' });
  is_deeply($AWS->call(events => 'PutEvents', { Entries => [ { Detail => 'café’' } ] }), { FailedEntryCount => 0 }, 'returns the answer');
  my $asked = $asked[0];
  is("$asked->{method} $asked->{url}", 'POST https://events.us-west-2.amazonaws.com/', 'where');
  is($asked->{headers}{'X-Amz-Target'}, 'AWSEvents.PutEvents', 'what');
  is($asked->{headers}{'Content-Type'}, 'application/x-amz-json-1.1', 'how');
  is_deeply(decode_json($asked->{content}), { Entries => [ { Detail => 'café’' } ] }, 'its text is encoded once');
};

subtest 'an email' => sub {
  $answering->({ content => '<SendEmailResponse><MessageId>m-1</MessageId></SendEmailResponse>' });
  is(Everything::Mail->send('x+y@example.org', { subject => 'Hé llo', body => "<p>é & ’</p>\n" }), 'm-1', 'returns its id');
  is($asked[0]{url}, 'https://email.us-west-2.amazonaws.com/', 'where');
  like($asked[0]{headers}{Authorization}, qr{/us-west-2/ses/aws4_request}, 'signed for the name the service goes by');
  my %form = map { split /=/, $_, 2 } split /&/, $asked[0]{content};
  is($form{'Destination.ToAddresses.member.1'}, 'x%2By%40example.org', 'to');
  is($form{'Message.Subject.Data'}, 'H%C3%A9%20llo', 'the subject');
  is($form{'Message.Body.Html.Data'}, '%3Cp%3E%C3%A9%20%26%20%E2%80%99%3C%2Fp%3E%0D%0A', 'the body');
  is("@form{qw(Action Version Message.Body.Html.Charset)}", 'SendEmail 2010-12-01 UTF-8', 'and the rest');

  my @warnings;
  local $SIG{__WARN__} = sub { push @warnings, @_ };
  $answering->({ status => 400, content => '<ErrorResponse><Error><Code>MessageRejected</Code><Message>x+y@example.org is not verified</Message></Error></ErrorResponse>' });
  ok(!Everything::Mail->send('x+y@example.org', { subject => 'Hello', body => '' }), 'one that is refused');
  is("@warnings", "Could not send the email 'Hello': SendEmail: 400 MessageRejected (address) is not verified\n\n", '... says why, without the address');
};

subtest 'files' => sub {
  $answering->();
  my $s3 = Everything::S3->new('sitemap');
  ok($s3->upload_data('dir/a b+c.xml', "<x>\xc3\xa9</x>", { content_type => 'application/xml', cache_control => 'max-age=60' }), 'one is stored');
  is("$asked[0]{method} $asked[0]{url}", 'PUT https://s3-us-west-2.amazonaws.com/sitemap.everything2.com/dir/a%20b%2Bc.xml', 'where');
  is_deeply([ @{$asked[0]{headers}}{qw(Content-Type Cache-Control)} ], [ 'application/xml', 'max-age=60' ], 'its type, and how long it keeps');
  is($asked[0]{content}, "<x>\xc3\xa9</x>", 'its bytes');

  $answering->({ content => "\x00\xff" });
  is($s3->get_key('k/one.pl'), "\x00\xff", 'one is read');
  is("$asked[0]{method} $asked[0]{url}", 'GET https://s3-us-west-2.amazonaws.com/sitemap.everything2.com/k/one.pl', 'from there');

  my @warnings;
  local $SIG{__WARN__} = sub { push @warnings, @_ };
  $answering->({ status => 404, content => '<Error><Code>NoSuchKey</Code><Message>No such key.</Message></Error>' });
  is($s3->get_key('gone'), undef, 'one that is not there');
  like("@warnings", qr/bucket=sitemap\.everything2\.com key=gone: .*404 NoSuchKey No such key\./, '... says so');
  is(scalar @asked, 1, '... and is asked for once');

  @warnings = ();
  ok(!$s3->upload_data('wide', "\x{2019}"), 'text that was never encoded is refused');
  like("@warnings", qr/has to be bytes/, '... and says so');
  is(Everything::S3->new('no such bucket'), undef, 'there is no bucket by another name');
};

subtest 'visitors\' browser errors' => sub {
  my $api = Everything::API::client_errors->new;
  my $put = sub { $answering->(@_); $api->_log_to_cloudwatch({ message => 'café', timestamp => 1735450000123 }); return map { $_->{headers}{'X-Amz-Target'} =~ s/.*\.//r } @asked };
  is_deeply([ $put->({}) ], [ 'PutLogEvents' ], 'one call, usually');
  my $sent = decode_json($asked[0]{content});
  is($sent->{logEvents}[0]{timestamp}, 1735450000123, 'when');
  is(JSON::from_json($sent->{logEvents}[0]{message})->{message}, 'café', 'what');
  is_deeply([ $put->({ status => 400, content => '{"__type":"ResourceNotFoundException","message":"The specified log stream does not exist."}' }, {}) ],
    [ qw(PutLogEvents CreateLogStream PutLogEvents) ], 'the first of the day makes its stream');
};

subtest 'a line in a log' => sub {
  $answering->({});
  my $before = int(Time::HiRes::time() * 1000);
  ok($AWS->write_log('/a/group', 'a-stream', { b => 1, a => 'café' }), 'is sent');
  my $sent = decode_json($asked[0]{content});
  is_deeply([ @$sent{qw(logGroupName logStreamName)} ], [ '/a/group', 'a-stream' ], 'to its log');
  is($sent->{logEvents}[0]{message}, '{"a":"café","b":1}', 'as JSON');
  cmp_ok($sent->{logEvents}[0]{timestamp}, '>=', $before, 'with the time now');

  $answering->({ status => 400, content => '{"__type":"AccessDeniedException","message":"no"}' });
  ok(!eval { $AWS->write_log('/a/group', 'a-stream', {}) }, 'one that is refused');
  like($@, qr/AccessDenied/, '... says so');
  is(scalar @asked, 1, '... and no stream is made for it');
};

subtest 'the cron metric' => sub {
  $answering->({ content => '<PutMetricDataResponse/>' });
  Everything::Cron::Runner->new->_emit_metric(2);
  is($asked[0]{content}, 'Action=PutMetricData&MetricData.member.1.MetricName=UnhealthyJobs&MetricData.member.1.Unit=Count&MetricData.member.1.Value=2&Namespace=E2%2FCron&Version=2010-08-01', 'is a form');
};

subtest 'the database password' => sub {
  my $config = Everything::Configuration->new;
  local *Everything::Configuration::_filesystem_default = sub { return $_[2] };
  $answering->({ content => '{"SecretList":[{"Name":"Other","ARN":"arn:1"},{"Name":"E2DBMasterPassword","ARN":"arn:2"}]}' }, { content => '{"SecretString":"{\"password\":\"placeholder\"}"}' });
  is($config->_build_everypass, 'placeholder', 'comes from the secret by its name');
  is_deeply(decode_json($asked[1]{content}), { SecretId => 'arn:2' }, '... and that one is asked for');
  $answering->({ status => 400, content => '{"__type":"AccessDeniedException"}' });
  is($config->_build_everypass, '', 'and is empty if it can\'t be had');
};

subtest 'when a call fails' => sub {
  my $asking = sub { $answering->(@_); return eval { $AWS->call(secretsmanager => 'ListSecrets'); 'done' } || $@ };
  is($asking->({ status => 503, content => '' }, { status => 599, content => "Could not connect\n" }, {}), 'done', 'it is tried again');
  is($waits, 2, '... after waiting each time');
  is($asking->({ status => 400, content => '{"__type":"ThrottlingException","message":"Rate exceeded"}' }, {}), 'done', 'also if AWS says to slow down');
  is($asking->({ status => 500, content => '{"message":"broken"}' }), "ListSecrets: 500 broken\n", 'it gives up in the end');
  is(scalar @asked, 4, '... after four');
  $answering->({ status => 503, content => '' });
  ok(!eval { $AWS->call(events => 'PutEvents'); 1 } && @asked == 2, 'a report is given up on sooner');
  is($asking->({ status => 403, content => '{"__type":"AccessDeniedException","Message":"No."}' }), "ListSecrets: 403 AccessDeniedException No.\n", 'a refusal is final');
  is(scalar @asked, 1, '... the first time');
  unlike($_, qr/wJalr|AKID/, 'no keys in what it says') foreach $asking->({ status => 403, content => '' });
};

subtest 'what is logged' => sub {
  my $logged = sub {
    my $code = shift;
    $answering->(@_);
    my $err = '';
    { local *STDERR; open STDERR, '>', \$err or die $!; $code->(); }
    return [ map { my $line = decode_json($_); delete $line->{time}; $line } $err =~ /^E2EVENT (\{.*\})$/mg ];
  };
  my $list = sub { eval { $AWS->call(secretsmanager => 'ListSecrets') } };
  my %line = (event => 'aws_call', service => 'secretsmanager', action => 'ListSecrets', seconds => 0);
  is_deeply($logged->($list, {}), [], 'nothing, usually');
  is_deeply($logged->($list, { status => 503, content => '' }, {}), [ { %line, outcome => 'done', tries => 2, said => '503' } ], 'one that needed another try');
  is_deeply($logged->($list, { status => 403, content => '{"__type":"AccessDenied"}' }), [ { %line, outcome => 'failed', tries => 1, said => 'ListSecrets: 403 AccessDenied' } ], 'one that failed');

  my $write   = sub { eval { $AWS->write_log('/a/group', 'a-stream', {}) } };
  my $missing = { status => 400, content => '{"__type":"ResourceNotFoundException"}' };
  is_deeply($logged->($write, $missing, {}), [], 'nothing for the first line in a log, which makes its stream');
  is_deeply($logged->($write, $missing, { status => 400, content => '{"__type":"ResourceAlreadyExistsException"}' }, {}), [], '... or finds that another server just did');
  is_deeply([ map { "$_->{action} $_->{outcome}" } @{ $logged->($write, $missing, $missing, $missing) } ], [ 'CreateLogStream failed', 'PutLogEvents failed' ], 'one that never got there');

  my $now = 1000;
  { local *Time::HiRes::time = sub { return $now += 2 };
    is_deeply($logged->($list, {}), [ { %line, outcome => 'done', tries => 1, seconds => 2, said => undef } ], 'one that took two seconds'); }

  my $report = $logged->(sub { local $SIG{__WARN__} = sub {}; Everything::Log->report(error => 'broken') },
    { content => '{"FailedEntryCount":1,"Entries":[{"ErrorCode":"InternalFailure","ErrorMessage":"Sorry"}]}' });
  is($report->[0]{said}, 'PutEvents: not taken: InternalFailure Sorry', 'an error report that was accepted and then refused');

  my $mail = $logged->(sub { local $SIG{__WARN__} = sub {}; Everything::Mail->send('x+y@example.org', { subject => 'Hello', body => '' }) },
    { status => 400, content => '<Error><Code>MessageRejected</Code><Message>x+y@example.org is not verified</Message></Error>' });
  is($mail->[0]{said}, 'SendEmail: 400 MessageRejected (address) is not verified', 'an email that failed, without the address');

  delete local @ENV{qw(AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY)};
  is($logged->($list, {})->[0]{said}, 'there are no keys for AWS here', 'one there were no keys for');
};

subtest 'the container\'s keys' => sub {
  delete local @ENV{qw(AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY)};
  $answering->();
  ok(!eval { $AWS->call(events => 'PutEvents'); 1 }, 'without any keys there is no call');
  is("$@/" . @asked, "there are no keys for AWS here\n/0", '... and it says so');

  local $ENV{AWS_CONTAINER_CREDENTIALS_RELATIVE_URI} = '/v2/credentials/x';
  my $keys = sub { return { content => sprintf '{"AccessKeyId":"%s","SecretAccessKey":"s","Token":"t","Expiration":"%s"}', $_[0], POSIX::strftime('%Y-%m-%dT%H:%M:%SZ', gmtime(time + $_[1])) } };
  $answering->($keys->('FIRST', 200), {}, $keys->('SECOND', 3600), {});
  $AWS->call(events => 'PutEvents') foreach 1 .. 3;
  is($asked[0]{url}, 'http://169.254.170.2/v2/credentials/x', 'come from its own address');
  my @by = map { ($_->{headers}{Authorization} // 'asks') =~ s/.*Credential=(\w+).*/$1/r } @asked;
  is_deeply(\@by, [ qw(asks FIRST asks SECOND SECOND) ], 'are asked for again shortly before they run out, and kept until then');
  is($asked[1]{headers}{'X-Amz-Security-Token'}, 't', 'with their token');
};

done_testing;
