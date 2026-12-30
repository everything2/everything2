#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions RequireExtendedFormatting RequireLineBoundaryMatching RequireDotMatchAnything)
## no critic (ValuesAndExpressions ProhibitInterpolationOfLiterals ProhibitMagicNumbers)

# /api/notifications: the list, and dismissing one

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Application;
use Everything::API::notifications;
use MockRequest;
use TestSeed;

$SIG{__WARN__} = sub {
	my $warning = shift;
	warn $warning unless $warning =~ /Could not open log/
	                  || $warning =~ /Use of uninitialized value/;
};

initEverything('development-docker');

my $APP = $Everything::APP;
my $api = Everything::API::notifications->new();
ok($DB && $api, 'the database and the API');

my @made;
END {
  if ($DB) {
    $DB->sqlDelete('notified', 'notified_id=' . int($_)) foreach @made;
    TestSeed::cleanup($DB);
  }
}

my $member = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'notified')->{node_id});
my $other  = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'other')->{node_id});
my $guest  = $APP->node_by_id($Everything::CONF->guest_user);

sub create_test_notification {
  my ($user) = @_;
  $DB->sqlInsert('notified', {
    user_id => $user->node_id,
    notification_id => 1,
    -notified_time => 'now()',   # dash-prefix = literal SQL now(); a quoted epoch/string fails 8.4 strict mode
    is_seen => 0,
    args => '{}'
  });
  push @made, scalar $DB->sqlSelect('LAST_INSERT_ID()');
  return $made[-1];
}

sub dismiss {
  my ($user, $postdata) = @_;
  return @{$api->dismiss(MockRequest->new(user => $user, postdata => $postdata))};
}

sub is_seen { return $DB->sqlSelect('is_seen', 'notified', 'notified_id=' . int($_[0])) }

subtest 'Dismiss notification - success' => sub {
  my $kept = create_test_notification($member);
  my $notified_id = create_test_notification($member);

  my ($status, $data) = dismiss($member, { notified_id => $notified_id });

  is($status, 200, 'Returns HTTP 200 OK');
  is($data->{success}, 1, 'Returns success flag');
  is($data->{notified_id}, $notified_id, 'Returns notified_id');
  is(ref $data->{notifications}, 'ARRAY', 'and the ones that are left');
  foreach my $left (@{$data->{notifications}}) {
    isnt($left->{notified_id}, $notified_id, '...which that one is not among');
    ok(exists $left->{html}, '...as the page shows them');
  }

  is(is_seen($notified_id), 1, 'Notification marked as seen in database');
  is(is_seen($kept), 0, 'and no other');
};

subtest 'The list says whether they have chosen their notifications yet' => sub {
  my $ask = sub {
    my ($vars) = @_;
    my $row = $DB->getNodeById($member->node_id, 'force');
    Everything::Settings->save($row, $vars);
    my ($status, $data) = @{$api->get_all(MockRequest->new(user => $APP->node_by_id($member->node_id)))};
    is($status, 200, 'answers');
    return $data->{showSettings};
  };

  is($ask->({}), 1, 'not yet');
  is($ask->({ settings => '{"notifications":{}}' }), 0, 'already');
};

subtest 'Dismiss notification - what it needs' => sub {
  foreach my $postdata ({ notified_id => 'invalid' }, {}) {
    my ($status, $data) = dismiss($member, $postdata);
    is($status, 400, 'Returns HTTP 400 Bad Request');
    like($data->{error}, qr/notified_id/, 'Error message mentions notified_id');
  }

  my ($status, $data) = dismiss($member, { notified_id => 99999999 });
  is($status, 404, 'Returns HTTP 404 Not Found');
  like($data->{error}, qr/not found/i, 'Error message indicates not found');
};

subtest "Dismiss notification - can't dismiss another user's notification" => sub {
  my $notified_id = create_test_notification($other);

  my ($status, $data) = dismiss($member, { notified_id => $notified_id });
  is($status, 403, 'Returns HTTP 403 Forbidden');
  like($data->{error}, qr/cannot dismiss/i, 'Error message indicates permission denied');

  ($status) = dismiss($guest, { notified_id => $notified_id });
  is($status, 401, 'Guest users return HTTP 401 Unauthorized');

  is(is_seen($notified_id), 0, 'Notification still not seen in database');
};

done_testing();
