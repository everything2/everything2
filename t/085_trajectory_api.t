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
use Everything::API::trajectory;
use MockRequest;

# Initialize Everything
initEverything('development-docker');

ok($DB, 'Database connection established');
ok($APP, 'Application object created');

my $api = Everything::API::trajectory->new();
ok($api, 'Created trajectory API instance');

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
is($routes->{'get_data'}, 'get_data', 'get_data route exists');

#############################################################################
# Test: Guest user denied
#############################################################################

subtest 'Authorization: guest users blocked' => sub {
    plan tests => 4;

    my $guest_request = MockRequest->new(
        node_id => 0,
        title => 'Guest User',
        is_guest_flag => 1,
        nodedata => $guest_user
    );

    my $result = $api->get_data($guest_request);
    is($result->[0], $api->HTTP_OK, 'get_data answers guests with a 200');
    is($result->[1]{success}, 0, '... that is not a success');
    like($result->[1]{error}, qr/logged in/i, 'Error mentions login required');
    ok(!exists $result->[1]{data}, 'No statistics for guests');
};

#############################################################################
# Test: get_data - how the numbers are gathered. First, before any other test fills the
# remembered counts.
#############################################################################

my $fetch = sub {
    my ($back_to_year) = @_;
    return $api->get_data(MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        query_params => { back_to_year => $back_to_year }
    ))->[1];
};
my $this_year = (gmtime)[5] + 1900;
my $this_month = (gmtime)[4] + 1;

# A finished year with writeups and C!s of this test's own: no other test has any then, so nothing
# is added between counting them here and in the API.
my $finished_year = 2005;
my @writeups = map {
    my ($day, $author) = @$_;
    my $id = $DB->insertNode("trajectory $day $$ " . time, 'writeup', $author, { publishtime => "$finished_year-$day 12:00:00" }, 1);
    $DB->sqlUpdate('node', { createtime => "$finished_year-$day 11:00:00" }, "node_id=$id");
    $id;
} [ '02-01', $normal_user ], [ '02-28', $normal_user ], [ '02-14', $DB->getNode('root', 'user') ], [ '12-31', $normal_user ];
$DB->sqlInsert('coolwriteups', { coolwriteups_id => $_, cooledby_user => 2000000085, tstamp => "$finished_year-12-31 23:59:59" }) for @writeups[0, 1];
END {
    if ($DB && @writeups) {
        $DB->sqlDelete('coolwriteups', 'coolwriteups_id IN (' . join(',', @writeups) . ')');
        for my $id (@writeups) { my $node = $DB->getNodeById($id, 'force') or next; $DB->nukeNode($node, -1, 1) }
    }
}

subtest 'get_data: a long report is gathered once, then remembered' => sub {
    # C!s in a month no other test touches; ids no real row uses
    my $cleanup = sub { $DB->sqlDelete('coolwriteups', 'coolwriteups_id IN (2000000851, 2000000852)') };
    $cleanup->();
    $DB->sqlInsert('coolwriteups', { coolwriteups_id => $_, cooledby_user => 2000000085, tstamp => '2003-05-31 23:59:59' })
        for (2000000851, 2000000852);

    my $queries = 0;
    my ($first, $first_queries, $again);
    {
        no warnings 'redefine';
        my ($one, $many) = (\&Everything::NodeBase::sqlSelect, \&Everything::NodeBase::sqlSelectMany);
        local *Everything::NodeBase::sqlSelect = sub { $queries++; goto &$one };
        local *Everything::NodeBase::sqlSelectMany = sub { $queries++; goto &$many };
        $first = $fetch->(1999);
        ($first_queries, $queries) = ($queries, 0);
        $again = $fetch->(1999);
    }
    $cleanup->();

    my $years = $this_year - 1999 + 1;
    cmp_ok($first_queries, '<=', 3 * $years + 20, 'three queries a year, plus a few node lookups');
    cmp_ok($queries, '<=', 5, 'asking again uses the remembered counts');
    is_deeply($again->{data}, $first->{data}, '... and gives the same report');

    is(scalar(@{ $first->{data} }), ($years - 1) * 12 + $this_month, 'every month from January 1999 to now');
    is_deeply([ @{ $first->{data}[0] }{qw(year month)} ], [ $this_year, $this_month ], 'newest month first');
    is_deeply([ @{ $first->{data}[-1] }{qw(year month)} ], [ 1999, 1 ], 'January 1999 last');

    my ($may) = grep { $_->{year} == 2003 && $_->{month} == 5 } @{ $first->{data} };
    is($may->{cool_count}, 2, 'C!s count in the month they were spent');
    is($may->{cnw_ratio}, '0.00', 'no writeups, no ratio');
};

#############################################################################
# Test: get_data - default parameters
#############################################################################

subtest 'get_data: default parameters' => sub {
    plan tests => 7;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        query_params => {}
    );

    my $result = $api->get_data($request);
    is($result->[0], $api->HTTP_OK, 'Returns HTTP 200');
    is($result->[1]{success}, 1, 'Response is a success');
    ok(exists $result->[1]{data}, 'Response has data array');
    is(ref($result->[1]{data}), 'ARRAY', 'data is an array');
    ok(exists $result->[1]{current_year}, 'Response has current_year');
    ok(exists $result->[1]{back_to_year}, 'Response has back_to_year');

    # Check that back_to_year is 5 years ago by default
    my $expected_back_year = (localtime)[5] + 1900 - 5;
    is($result->[1]{back_to_year}, $expected_back_year, 'Default back_to_year is 5 years ago');
};

#############################################################################
# Test: get_data - with custom back_to_year
#############################################################################

subtest 'get_data: custom back_to_year' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        query_params => { back_to_year => 2022 }
    );

    my $result = $api->get_data($request);
    is($result->[0], $api->HTTP_OK, 'Returns HTTP 200');
    is($result->[1]{back_to_year}, 2022, 'back_to_year matches request');
};

#############################################################################
# Test: get_data - minimum year is 1999
#############################################################################

subtest 'get_data: minimum year clamped to 1999' => sub {
    plan tests => 2;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        query_params => { back_to_year => 1990 }
    );

    my $result = $api->get_data($request);
    is($result->[0], $api->HTTP_OK, 'Returns HTTP 200');
    is($result->[1]{back_to_year}, 1999, 'back_to_year clamped to 1999');
};

#############################################################################
# Test: get_data - data structure validation
#############################################################################

subtest 'get_data: data structure validation' => sub {
    plan tests => 7;

    my $request = MockRequest->new(
        node_id => $normal_user->{node_id},
        title => $normal_user->{title},
        is_guest_flag => 0,
        nodedata => $normal_user,
        query_params => { back_to_year => 2024 }
    );

    my $result = $api->get_data($request);
    is($result->[0], $api->HTTP_OK, 'Returns HTTP 200');

    my $data = $result->[1]{data};
    ok(scalar(@$data) >= 1, 'Got at least one month of data');

    my $first_month = $data->[0];
    ok(exists $first_month->{year}, 'Month has year');
    ok(exists $first_month->{month}, 'Month has month');
    ok(exists $first_month->{writeup_count}, 'Month has writeup_count');
    ok(exists $first_month->{user_count}, 'Month has user_count');
    ok(exists $first_month->{cool_count}, 'Month has cool_count');
};

subtest 'get_data: a finished year matches month-by-month counts' => sub {
    my $type = $DB->getType('writeup')->{node_id};
    my $y = $finished_year;
    my %month = map { $_->{month} => $_ } grep { $_->{year} == $y } @{ $fetch->($y)->{data} };
    for my $m (1 .. 12) {
        my $from = sprintf('%d-%02d-01', $y, $m);
        my $in = sub { "$_[0] >= '$from' AND $_[0] < DATE_ADD('$from', INTERVAL 1 MONTH)" };
        is_deeply(
            [ @{ $month{$m} }{qw(writeup_count user_count cool_count)} ],
            [ map { int } (
                scalar $DB->sqlSelect('COUNT(*)', 'node JOIN writeup ON writeup_id=node_id', "type_nodetype=$type AND " . $in->('publishtime')),
                scalar $DB->sqlSelect('COUNT(DISTINCT author_user)', 'node', "type_nodetype=$type AND " . $in->('createtime')),
                scalar $DB->sqlSelect('COUNT(*)', 'coolwriteups', $in->('tstamp')),
            ) ],
            "$y-$m"
        );
    }
    is_deeply([ @{ $month{2} }{qw(writeup_count user_count cool_count)} ], [ 3, 2, 0 ], 'three writeups in February, by two members');
    is_deeply([ @{ $month{12} }{qw(writeup_count user_count cool_count)} ], [ 1, 1, 2 ], 'one in December, and two C!s');
};

subtest 'get_data: unusual years' => sub {
    is($fetch->($this_year + 50)->{back_to_year}, $this_year, 'a later year means this year');
    is(scalar(@{ $fetch->($this_year + 50)->{data} }), $this_month, '... and reports its months');
    is($fetch->($_)->{back_to_year}, $this_year - 5, "'$_' means the default") for ('', '0', 'nan', 'inf', 'abc');
};

done_testing();

=head1 NAME

t/085_trajectory_api.t - Tests for Everything::API::trajectory

=head1 DESCRIPTION

Tests for the site trajectory API covering:
- Authorization (guest users blocked)
- Default parameters (5 years back)
- Custom back_to_year parameter
- Minimum year clamping (1999)
- Data structure validation

=head1 AUTHOR

Everything2 Development Team

=cut
