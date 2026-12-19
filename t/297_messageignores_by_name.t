#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 297_messageignores_by_name.t
#
# Ignoring someone by name (POST /api/messageignores/create { ignore => name })
# stores their id, and ignoring them again is a no-op that returns them, as it
# is by id (#4665). Requests go through the app (app.psgi), as a signed-in
# member would make them.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $APP = $Everything::APP;

my $me    = TestSeed::make_user($DB, $APP, label => 'ign', password => 'pw');
my $other = TestSeed::make_user($DB, $APP, label => 'ign-t');
my $group = $DB->getNode('edev', 'usergroup');
ok($me && $other && $group, 'a member, someone to ignore, and a usergroup');
my $uid = $me->{node_id};

my $cookie = sub {
    my $u = $DB->getNodeById($uid, 'force');
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
};
my $post = sub {
    my ($path, $body) = @_;
    my $res = $test->request(HTTP::Request::Common::POST($path, Cookie => $cookie->(),
        'Content-Type' => 'application/json', Content => encode_json($body || {})));
    return ($res->code, eval { decode_json($res->content) });
};
my $ignore = sub { return $post->('/api/messageignores/create', { ignore => $_[0] }) };
my $rows = sub {
    my ($target) = @_;
    return $DB->sqlSelect('COUNT(*)', 'messageignore', "messageignore_id=$uid AND ignore_node=$target->{node_id}");
};
my $all_rows = sub { return $DB->sqlSelect('COUNT(*)', 'messageignore', "messageignore_id=$uid") };

subtest 'ignore a member by name, twice' => sub {
    for my $try (1, 2) {
        my ($code, $body) = $ignore->($other->{title});
        is($code, 200, "ignore #$try: HTTP 200");
        is($body->{node_id}, $other->{node_id}, "ignore #$try: returns the member");
        is($body->{type}, 'user', "ignore #$try: as a user");
    }
    is($rows->($other), 1, 'one ignore row, for the member');
    is($all_rows->(), 1, 'and no other');
};

subtest 'ignore a usergroup by name, twice' => sub {
    for my $try (1, 2) {
        my ($code, $body) = $ignore->($group->{title});
        is($code, 200, "ignore #$try: HTTP 200");
        is($body->{node_id}, $group->{node_id}, "ignore #$try: returns the usergroup");
    }
    is($rows->($group), 1, 'one ignore row, for the usergroup');
};

subtest 'by id and by name agree' => sub {
    my ($code, $body) = $post->('/api/messageignores/create', { ignore_id => $other->{node_id} });
    is($code, 200, 'ignoring by id after by name: HTTP 200');
    is($body->{node_id}, $other->{node_id}, 'returns the same member');
    is($rows->($other), 1, 'still one row');
};

subtest 'an unknown name' => sub {
    my ($code) = $ignore->("nobody by this name $$");
    is($code, 400, 'is a bad request (documented)');
    is($all_rows->(), 2, 'and nothing is stored');
};

subtest 'unignore' => sub {
    my ($code, $body) = $post->("/api/messageignores/$other->{node_id}/action/delete");
    is($code, 200, 'HTTP 200');
    is($rows->($other), 0, 'the member is no longer ignored');
    ($code, $body) = $ignore->($other->{title});
    is($code, 200, 'and can be ignored by name again');
    is($rows->($other), 1, 'one row');
};

$DB->sqlDelete('messageignore', "messageignore_id=$uid");
TestSeed::cleanup($DB);

done_testing();
