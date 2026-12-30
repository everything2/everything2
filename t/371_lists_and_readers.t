#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Bookmarks, categories, sidebars, ignore lists, search and Recent Nodes list what the member can
# read, through the real routes.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestRoute;
use TestSeed;

initEverything 'everything';

my $DB  = $Everything::DB;
my $APP = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB; }

my $route  = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $owner  = TestSeed::make_user($DB, $APP, label => 'owner', password => 'pass-word');
my $reader = TestSeed::make_user($DB, $APP, label => 'reader', password => 'pass-word', experience => 50000, numwriteups => 100);
my $root   = $DB->getNode('root', 'user');
my $tag    = "listed$$" . time();

my @made;
my $make = sub {
    my ($title, $type, $author, $data) = @_;
    my $id = $DB->insertNode("$title $tag", $DB->getType($type), $author, $data || {}, 1);
    push @made, $id;
    return $id;
};
my $draft  = $make->('Draft', 'draft', $owner, { doctext => 'x' });
my $debate = $make->('Debate', 'debate', $root, { restricted => $DB->getNode('gods', 'usergroup')->{node_id} });
my $topic  = $make->('Topic', 'e2node', $owner);
my $cat    = $make->('Category', 'category', $reader);

# Bookmarks
my $marked = sub {
    my ($who, $id) = @_;
    return $DB->sqlSelect('COUNT(*)', 'links', "from_node=$who->{node_id} AND to_node=" . int($id)
        . ' AND linktype=' . $DB->getNode('bookmark', 'linktype')->{node_id});
};
is($route->post($reader, "/api/cool/bookmark/$topic")->{bookmarked}, 1, 'a member bookmarks an e2node');
is($route->post($reader, "/api/cool/bookmark/$topic")->{bookmarked}, 0, '...and takes it off again');
is($route->post($reader, "/api/cool/bookmark/$draft")->{success}, 0, "someone else's draft isn't found");
is($marked->($reader, $draft), 0, '...and nothing is saved');

# Categories
my $r = $route->post($reader, '/api/category/add_member', { category_id => $cat, node_id => $topic });
ok($r->{success}, 'an e2node goes in a category') or diag explain $r;
$r = $route->post($reader, '/api/category/add_member', { category_id => $cat, node_id => $draft });
is($r->{error}, 'Target node not found', "someone else's draft doesn't");

# Sidebar
my $nodelet = $DB->getNode('Recent Nodes', 'nodelet')->{node_id};
$route->post($reader, '/api/nodelets', { nodelet_ids => [$nodelet, $draft] });
is_deeply([map { $_->{node_id} } @{ $route->get($reader, '/api/nodelets')->{nodelets} || [] }], [$nodelet],
    'the sidebar holds nodelets');

# Recent Nodes
my $trail = sub {
    my ($user, @ids) = @_;
    my $fresh = $DB->getNodeById($user->{node_id}, 'force');
    my $vars  = Everything::Settings->of($fresh);
    $vars->{nodetrail} = join(',', @ids);
    $vars->{nodelets}  = $nodelet;
    Everything::Settings->save($fresh, $vars);
    my $page = $route->get($user, "/api/pagestate?node_id=$nodelet");
    return [map { $_->{node_id} } @{ $page->{recentNodes} || ($page->{e2} || {})->{recentNodes} || [] }];
};
is_deeply($trail->($reader, $topic, $draft, $debate), [$topic], 'Recent Nodes lists what the member can read');
is_deeply($trail->($owner, $topic, $draft), [$topic, $draft], '...their own drafts too');
ok($route->post($reader, '/api/preferences/set', { nodetrail => '' }), 'the list can be cleared');
is($route->status, 200, '...by its button');

# Ignore list
$r = $route->post($reader, '/api/messageignores/create', { ignore => $owner->{title} });
is($r->{title}, $owner->{title}, 'a member can be ignored by name') or diag explain $r;
$route->post($reader, '/api/messageignores/create', { ignore_id => $draft });
is($DB->sqlSelect('COUNT(*)', 'messageignore', "messageignore_id=$reader->{node_id} AND ignore_node=" . int($draft)),
    0, 'only members and usergroups go on the list');
$DB->sqlDelete('messageignore', "messageignore_id=$reader->{node_id}");

# Search
my $found = sub {
    my ($user) = @_;
    my $page = $route->get($user, "/api/node_search?q=$tag&scope=all");
    return { map { $_->{node_id} => 1 } @{ $page->{results} || [] } };
};
ok($found->($_)->{$topic}, 'search finds the e2node') for ($reader, undef);
ok(!$found->($_)->{$debate}, 'search lists discussions for their readers') for ($reader, undef);

for my $id (reverse @made) {
    $DB->sqlDelete('links', 'to_node=' . int($id) . ' OR from_node=' . int($id));
    $DB->nukeNode($DB->getNodeById($id, 'force'), -1, 0, 1);
    $DB->sqlDelete('tomb', 'node_id=' . int($id));
}

done_testing();
