#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# What Show User Vars and Viewvars list from the user record, and a collaboration's lock when its
# page is viewed and when it's unlocked, through the real routes.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use POSIX qw(strftime);
use Everything;
use TestRoute;

initEverything 'everything';

my $DB    = $Everything::DB;
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $root  = $DB->getNode('root', 'user');

my %given = (
    'show user vars' => $route->get($root, '/api/show_user_vars'),
    'viewvars'       => $route->page($root, $DB->getNode('viewvars', 'restricted_superdoc')->{node_id}),
);
for my $page (sort keys %given) {
    my %listed = map { $_->{key} => 1 } @{ $given{$page}{user_data} || [] };

    ok($listed{$_}, "$page lists $_") for qw(title experience lasttime email);
    ok(!$listed{$_}, "$page leaves out $_") for qw(vars passwd salt user_salt validationkey session_id);
}

my $id = $DB->insertNode('Lock page test ' . $$ . time(), $DB->getType('collaboration'), $root, {});
$DB->sqlUpdate('collaboration',
    { locktime => strftime('%Y-%m-%d %H:%M:%S', localtime), lockedby_user => $root->{node_id} },
    'collaboration_id=' . int($id));
$DB->getCache->removeNode($DB->getNodeById($id, 'force'));
my $holder = sub { return $DB->sqlSelect('lockedby_user', 'collaboration', 'collaboration_id=' . int($id)) };

my $data = $route->page($root, "$id&unlock=true");
is($data->{is_locked_by_me}, 1, 'the page says who holds the lock');
$route->get($root, "/?node_id=$id&unlock=true");
is($route->status, 200, 'the page loads');
is($holder->(), $root->{node_id}, 'viewing the page keeps the lock');

my $r = $route->post($root, "/api/collaborations/$id/action/unlock");
ok($r->{success}, 'the unlock button releases it') or diag explain $r;
is($holder->(), 0, 'nobody holds the lock');

$DB->nukeNode($DB->getNodeById($id, 'force'), -1, 0, 1);
$DB->sqlDelete('tomb', 'node_id=' . int($id));

done_testing();
