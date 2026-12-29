#!/usr/bin/perl -w
# Everything::Log: what's written, and what production reports.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use File::Temp qw(tempdir);
use JSON qw(decode_json);
use Safe;
use Test::More;
use Everything;

initEverything 'everything';

my $dir = tempdir(CLEANUP => 1);
my $slurp = sub { my ($file) = @_; open my $in, '<', $file or return ''; local $/; return <$in> };

subtest 'the development log' => sub {
  local $ENV{E2_DEV_LOG} = "$dir/dev";
  no warnings 'redefine';
  { local *Everything::Configuration::environment = sub { return 'production' }; Everything::Log->dev('not here') }
  is($slurp->("$dir/dev"), '', 'is only written in development');
  local *Everything::Configuration::environment = sub { return 'development' };
  Everything::Log->dev('one'); my $line = __LINE__;
  like($slurp->("$dir/dev"), qr/\A\w{3} \w{3} \d\d \d\d:\d\d[AP]M: main:$line - one\n\z/, 'says when, and where from');
};

subtest "the app's file" => sub {
  no warnings 'redefine';
  local *Everything::Configuration::logdirectory = sub { return $dir };
  Everything::Log->to_file($_) for 'first', 'second', undef;
  my ($file) = glob "$dir/e2app.*.log";
  like($file, qr/e2app\.\d{10}\.log\z/, 'is one for each hour');
  like($slurp->($file), qr/: first\n.*: second\n.*: \n\z/, 'and is added to');
  local *Everything::Configuration::logdirectory = sub { return "$dir/nowhere" };
  ok(!eval { Everything::Log->to_file('lost'); 1 }, "one that can't be written is an error");
};

like(Everything::Log->line("done\n"), qr/\A\[\w+ .*\]\[$$\]\[514_logs\.t\] done\n\z/, 'a line for a job to print');

subtest 'an event' => sub {
  my $said = '';
  my $say = sub { local *STDERR; open STDERR, '>', \$said or die $!; Everything::Log->event(@_); return $said };
  my $json = $say->('upload', { user => "caf\x{e9}" }) =~ s/\AE2EVENT //r;
  my $event = decode_json($json);
  is_deeply([ @$event{qw(event user)} ], [ 'upload', "caf\x{e9}" ], 'is a line of JSON');
  like($event->{time}, qr/ UTC\z/, '... with the time');
};

subtest 'what perl passes on' => sub {
  my @reported;
  no warnings 'redefine';
  local *Everything::Log::report = sub { shift; push @reported, [@_]; return };
  warn "watch out\n";
  is_deeply(\@reported, [ [ warning => "watch out\n" ] ], 'a warning is reported');
  @reported = ();
  eval { die "caught\n" };
  is_deeply(\@reported, [], 'an error that something catches is not');

  my $box = Safe->new;
  $box->reval(qq{die "inside\\n"});
  is($@, "inside\n", 'an error in a Safe compartment is still the error it was');
  is($box->reval(qq{warn "careful\\n"; 7}), 7, '... and a warning in one stops nothing');
  is_deeply(\@reported, [ [ warning => "careful\n" ] ], '... and is reported');
};

subtest 'a report' => sub {
  my @sent;
  no warnings qw(redefine once);
  local *Paws::service = sub { return bless {}, 'T514::Events' };
  local *T514::Events::PutEvents = sub { my ($self, %args) = @_; push @sent, @{$args{Entries}}; return 1 };
  local *Everything::Configuration::is_production = sub { return 0 };
  Everything::Log->report('error', 'broken');
  is(scalar @sent, 0, 'is only sent in production');

  local *Everything::Configuration::is_production = sub { return 1 };
  local ($Everything::HTML::USER, $Everything::HTML::REQUEST, $Everything::HTML::NODE);
  my $line = __LINE__; sub reporting { return Everything::Log->report(@_) } reporting('error', 'broken');
  is($sent[0]{EventBusName}, 'com.everything2.errors', 'goes to the errors');
  my $detail = decode_json($sent[0]{Detail});
  is_deeply([ @$detail{qw(type message)} ], [ 'error', 'broken' ], '... saying what it is');
  like($detail->{callstack}[-1], qr/514_logs\.t:$line:/, '... and where it was, last in the calls');

  Everything::Log->report('warning', 'Use of uninitialized value $x at y line 1');
  is($sent[1]{EventBusName}, 'com.everything2.uninitialized', 'an undefined value has its own place');
};

done_testing;
