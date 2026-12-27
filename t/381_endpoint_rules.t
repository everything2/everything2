#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Endpoints that do the same job follow the same rules: deleting, renaming, draft statuses, GP
# opt-outs, message length, bounties, registries and activation links.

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
my $root   = $DB->getNode('root', 'user');
my $member = TestSeed::make_user($DB, $APP, label => 'rules', password => 'pass-word', GP => 50, experience => 50000, numwriteups => 200);
my $tag    = $$ . time();

my @made;
my $make = sub {
    my ($title, $type, $author, $data) = @_;
    my $id = $DB->insertNode("$title $tag", $DB->getType($type), $author, $data || {}, 1);
    push @made, $id;
    return $id;
};
my $there = sub { return $DB->sqlSelect('COUNT(*)', 'node', 'node_id=' . int($_[0])) ? 1 : 0 };
my $delete = sub { my ($id, $api) = @_; return $route->post($root, '/api/' . ($api || 'nodes') . "/$id/action/delete") };

# Deleting
my $full    = $make->('Full e2node', 'e2node', $member);
my $writeup = $make->('Full e2node writeup', 'writeup', $member, { parent_e2node => $full });
$DB->insertIntoNodegroup($DB->getNodeById($full, 'force'), -1, $writeup);
like($delete->($full)->{error}, qr/Has writeups/, 'an e2node with writeups is not deleted');
ok($there->($full), '...and is still there');

my $linked = $make->('Linked e2node', 'e2node', $member);
$DB->sqlInsert('links', { from_node => $linked, to_node => $full, linktype => $DB->getNode('firmlink', 'linktype')->{node_id} });
like($delete->($linked)->{error}, qr/firmlink/, 'nor is a firm-linked one');
$DB->sqlDelete('links', 'from_node=' . int($linked));

my $kept = $make->('Kept document', 'document', $root);
$APP->setParameter($DB->getNodeById($kept), -1, 'prevent_nuke', 1);
like($delete->($kept)->{error}, qr/cannot be deleted/, 'nor is a node marked undeletable');
ok($there->($kept), '...and is still there');
$APP->delParameter($DB->getNodeById($kept), -1, 'prevent_nuke');

is($delete->($kept, 'usergroups')->{error}, 'not_found', 'the usergroup endpoint deletes usergroups only');
is($delete->($kept)->{deleted}, $kept, 'an ordinary document is deleted');
is($delete->($linked)->{deleted}, $linked, 'and an empty e2node');

# Renaming
my $renamed = $make->('Rename me', 'e2node', $member);
my $r = $route->post($root, '/api/e2nodes/bulk-rename', { renames => [{ from => "Rename me $tag", to => "  Renamed   [node] $tag" }] });
is($r->{results}[0]{status}, 'renamed', 'a bulk rename') or diag explain $r;
is($DB->getNodeById($renamed, 'force')->{title}, "Renamed node $tag", '...tidies the title');
is($r->{results}[0]{typed}, "Renamed   [node] $tag", '...and says which row of the form it was');
$r = $route->post($root, '/api/e2nodes/bulk-rename', { renames => 'x' });
is($r->{error}, 'Invalid request body', '...and wants a list');

# Drafts
my $draft = $route->post($member, '/api/drafts', { title => "Status draft $tag", doctext => 'x' })->{draft}{node_id};
push @made, $draft;
my $status = sub { return $route->get($member, "/api/drafts/$draft")->{draft}{status} };
for my $new (qw(shared findable public private)) {
    $route->post($member, "/api/drafts/$draft", { status => $new });
    is($status->(), $new, "a draft becomes $new");
}
for my $other (qw(removed nosuchstatus)) {
    is($route->post($member, "/api/drafts/$draft", { status => $other })->{error}, 'invalid_status', "...but not $other");
    is($status->(), 'private', '...and stays as it was');
}
$DB->sqlUpdate('draft', { publication_status => $DB->getNode('removed', 'publication_status')->{node_id} }, "draft_id=$draft");
$DB->getCache->removeNode($DB->getNodeById($draft, 'force'));
$r = $route->post($member, "/api/drafts/$draft", { status => 'removed', doctext => 'new text' });
ok($r->{success}, 'a removed draft can still be saved') or diag explain $r;
$DB->sqlUpdate('draft', { publication_status => 0 }, "draft_id=$draft");
$DB->getCache->removeNode($DB->getNodeById($draft, 'force'));
$r = $route->post($member, "/api/drafts/$draft", { status => $status->(), doctext => 'newer text' });
ok($r->{success}, 'and so can one with no status, which reads as unknown') or diag explain $r;
is($DB->sqlSelect('doctext', 'document', "document_id=$draft"), 'newer text', '...with its text');

# Opted out of GP
my $row  = sub { return $DB->sqlSelectHashref('GP, karma', 'user', "user_id=$member->{node_id}") };
my $bless = sub { return $route->post($root, '/api/superbless/grant_gp', { users => [{ username => $member->{title}, amount => 5 }] })->{results}[0] };
my $set = sub {
    my ($key, $value) = @_;
    my $user = $DB->getNodeById($member->{node_id}, 'force');
    my $vars = $APP->getVars($user);
    $vars->{$key} = $value;
    Everything::setVars($user, $vars);
};
$set->(GPoptout => 1);
my $before = $row->();
like($bless->()->{error}, qr/opted out/, 'a member who opted out is not blessed');
is_deeply($row->(), $before, '...and nothing changes');
my $hug = $route->post($root, '/api/superbless/fiery_hug', { users => [{ username => $member->{title} }] })->{results}[0];
ok($hug->{success}, 'the fiery bear still hugs them');
is_deeply($row->(), { %$before, karma => $before->{karma} - 1 }, '...which costs karma and no GP');
$DB->sqlDelete('message', 'msgtext=' . $DB->quote("/me hugs $member->{title}"));
$set->(GPoptout => 0);
ok($bless->()->{success}, 'one who opted back in is');
is($row->()->{GP}, $before->{GP} + 5, '...with the GP');

# Messages
$r = $route->post($member, '/api/messages/create', { for => $member->{title}, message => 'x' x 1001 });
is($r->{error}, 'That message is too long.', 'an endless message is refused');
ok($route->post($member, '/api/messages/create', { for => $member->{title}, message => 'x' x 512 })->{success}, 'a full-length one is sent');
$DB->sqlDelete($_, "author_user=$member->{node_id}") for qw(message message_outbox);

# Registries
my $forbid = { nodelock_node => $member->{node_id}, nodelock_user => $root->{node_id}, nodelock_reason => 'test' };
$DB->sqlInsert('nodelock', $forbid);
like($route->post($member, '/api/create_a_registry/create', { title => "Registry $tag" })->{error}, qr/forbidden/, 'registries follow the category rule');
$DB->sqlDelete('nodelock', "nodelock_node=$member->{node_id}");
$r = $route->post($member, '/api/create_a_registry/create', { title => "Registry $tag" });
ok($r->{success}, 'anyone else at the level makes one') or diag explain $r;
push @made, $r->{node_id} if $r->{node_id};

# Activation links
my $new = TestSeed::make_user($DB, $APP, label => 'activate', email => 'activate@example.com');
my $link = sub {
    my ($stored) = @_;
    $DB->sqlUpdate('user', { passwd => "sometoken|$stored", salt => 'salt', lasttime => undef }, "user_id=$new->{node_id}");
    $DB->getCache->removeNode($DB->getNodeById($new->{node_id}, 'force'));
    my $expiry;
    no warnings 'redefine';
    my $real = \&Everything::Application::getTokenLinkParameters;
    local *Everything::Application::getTokenLinkParameters = sub { $expiry = $_[4]; return $real->(@_) };
    local *Everything::Application::node2mail = sub { return 1 };
    my $sent = $route->post(undef, '/api/password/reset-request',
        { who => $new->{title}, password => 'abcdef1', passwordConfirm => 'abcdef1' });
    diag explain $sent unless $sent->{success};
    return $expiry;
};
my $later = time() + 3 * 86400;
is($link->($later), $later, 'a new activation link keeps the first one\'s expiry while it lasts');
$DB->sqlUpdate('seclog', { -seclog_time => 'NOW() - INTERVAL 6 MINUTE' }, "seclog_user=$new->{node_id}");    # one every five minutes
cmp_ok($link->(1_700_000_000), '>', time() + 9 * 86400, '...and gets ten days after that');

for my $id (@made) {
    my $node = $DB->getNodeById($id, 'force') or next;
    $DB->nukeNode($node, -1, 0, 1);
}
$DB->sqlDelete('tomb', 'node_id=' . int($_)) for @made;

done_testing();
