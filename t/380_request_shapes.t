#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Requests of the wrong shape (a body that isn't an object, a number that isn't one, a node type
# that doesn't exist) get an answer, not a server error. The same requests in the right shape work.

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
my $member = TestSeed::make_user($DB, $APP, label => 'shape', password => 'pass-word');
my $root   = $DB->getNode('root', 'user');

# Bodies
my $writeup = $DB->sqlSelect('writeup_id', 'writeup', '1=1 LIMIT 1');
for my $path ('/api/chatter/create', "/api/vote/writeup/$writeup", '/api/userinteractions/create', '/api/user/edit',
    '/api/xp/stats', '/api/xp/recalculate', '/api/messages/create', '/api/bounties') {
    for my $body ('[1,2]', '"text"', '7', '{bad', '') {
        $route->raw_post($member, $path, $body);
        cmp_ok($route->status, '<', 500, "$path answers " . ($body eq '' ? 'an empty body' : $body)) or diag $route->content;
    }
}
is($route->post($member, '/api/xp/stats', {})->{username}, $member->{title}, 'an object still works');

# The usergroup member actions take a list
my $group = $DB->insertNode("Shape group $$" . time(), $DB->getType('usergroup'), $root, {});
my $r = $route->raw_post($root, "/api/usergroups/$group/action/adduser", "[$member->{node_id}]");
is_deeply([map { $_->{node_id} } @{ $r->{group} || [] }], [$member->{node_id}], 'a list of members is added') or diag explain $r;
$DB->nukeNode($DB->getNodeById($group, 'force'), -1, 0, 1);
$DB->sqlDelete('tomb', 'node_id=' . int($group));

# Numbers
my $ticker = sub { return '/?node_id=' . $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($_[0])) };
my @numbers = (
    '/api/polls/list?limit=-1', '/api/polls/list?startat=-5', '/api/polls/list?limit=999999999',
    '/api/chatter?limit=nan', '/api/chatter?offset=nan', '/api/chatter?limit=-3',
    '/api/betweenthecracks/search?min_rep=nan', '/api/betweenthecracks/search?min_rep=1',
    $ticker->('My Votes XML Ticker') . '&p=-1',
    $ticker->('Cool Nodes XML Ticker II') . '&limit=x',
    $ticker->('Cool Nodes XML Ticker II') . '&startat=99999999999999999999999',
    $ticker->('Universal Message XML Ticker') . '&for_node=me&backtime=inf',
    $ticker->('Universal Message JSON Ticker') . '&for_node=me&backtime=inf',
);
for my $path (@numbers) {
    $route->get($member, $path);
    is($route->status, 200, "$path answers") or diag $route->content;
}
$route->get($root, "/api/homenode_inspector?$_=nan") && is($route->status, 200, "homenode inspector: $_") for qw(page gonetime maxwus);
$r = $route->get($member, '/api/polls/list?limit=2');
cmp_ok(scalar(@{ $r->{polls} || [] }), '<=', 2, 'a proper limit is kept');

# Titles and types
is($DB->getNode({ a => 1 }, 'user'), undef, 'an object is not a title');
is($DB->getNode(['root'], 'user'), undef, '...nor is a list');
is($DB->getNode('root', 'user')->{title}, 'root', '...a name is');
like($route->get($member, '/api/pagestate?title=root&type=nosuchtype')->{error}, qr/unknown type/, 'an unknown node type says so');
is($route->status, 200, '...with a 200');
ok($route->get($member, '/api/pagestate?title=root&type=user')->{contentData}, 'a known one loads the page')
    or diag explain [keys %{ $route->get($member, '/api/pagestate?title=root&type=user') }];
is($route->post($root, '/api/userimages/approve', { userId => 999999999 })->{error}, 'User not found', 'approving nobody\'s image');

# The image queue has a few entries for nodes that aren't members: approving one clears it
my $other = $DB->getNode('Findings:', 'superdoc')->{node_id};
$DB->sqlInsert('newuserimage', { newuserimage_id => $other });
ok($route->post($root, '/api/userimages/approve', { userId => $other })->{success}, 'an entry that is not a member is approved');
is($DB->sqlSelect('COUNT(*)', 'newuserimage', "newuserimage_id=$other"), 0, '...and leaves the queue');

done_testing();
