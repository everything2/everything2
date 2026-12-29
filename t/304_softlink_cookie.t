#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 304_softlink_cookie.t
#
# Softlinks come from the link a member followed, through app.psgi:
#
#   - the lastnode_id cookie (set by the page on a click) makes a softlink
#     from that e2node to the one reached; a new softlink gets both rows,
#     and following it again counts a hit on the direction travelled only;
#   - a link's ?lastnode_id wins over the cookie, and ?lastnode_id=0 means
#     "no softlink" even with a cookie;
#   - the redirect that tidies ?lastnode_id out of an e2node URL clears the
#     cookie, so the landing page doesn't count the same hop again;
#   - the page says which e2node a softlink from it starts at: the e2node,
#     or a writeup's parent; nothing elsewhere or for guests;
#   - a guest's click counts as well, without a record of who made it.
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

my $APP   = $Everything::APP;
my $root  = $DB->getNode('root', 'user');
my $thing = $DB->getNode('thing', 'writeuptype');
my $member = TestSeed::make_user($DB, $APP, label => 'softlink', password => 'blah');
ok($member, 'a member');

my $stamp = "Softlink $$ " . time();
my @e2nodes = map { $DB->insertNode("$stamp $_", 'e2node', $root, {}, 1) } qw(A B C D);
my ($A, $B, $C, $D) = @e2nodes;
my $wu = $DB->insertNode("$stamp A (thing)", 'writeup', $member,
    { parent_e2node => $A, doctext => 'A softlink test.', wrtype_writeuptype => $thing->{node_id} }, 1);
$DB->insertIntoNodegroup($DB->getNodeById($A, 'force'), -1, $wu);

END {
    if ($DB) {
        my $in = join(',', @e2nodes);
        $DB->sqlDelete('links', "from_node IN ($in) OR to_node IN ($in)");
        $DB->sqlDelete('softlink_creation', "from_node IN ($in) OR to_node IN ($in)");
        for my $id ($wu, @e2nodes) {
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my $login = do {
    my $u = $DB->getNodeById($member->{node_id}, 'force');
    $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
};
my $visit = sub {
    my ($path, $from_cookie) = @_;
    my $cookie = $login . (defined $from_cookie ? "; lastnode_id=$from_cookie" : '');
    return $test->request(HTTP::Request::Common::GET($path, Cookie => $cookie));
};
my $hits = sub {
    my ($from, $to) = @_;
    return int($DB->sqlSelect('hits', 'links', "from_node=$from AND to_node=$to AND linktype=0") || 0);
};

subtest 'the cookie makes a softlink, and following it again counts one direction' => sub {
    is($visit->("/node/$B", $A)->code, 200, 'the member reaches B having clicked from A');
    is($hits->($A, $B), 1, 'A -> B is made');
    is($hits->($B, $A), 1, '... with its reverse');

    $visit->("/node/$B", $A);
    is($hits->($A, $B), 2, 'following it again counts a hit on A -> B');
    is($hits->($B, $A), 1, '... and not on B -> A');
};

subtest '?lastnode_id=0 means no softlink, even with a cookie' => sub {
    my $res = $visit->("/node/$C?lastnode_id=0", $A);
    is($res->code, 303, 'the member follows a lastnode_id=0 link to C (tidied to the clean URL)');
    ok(scalar(grep { /^lastnode_id=;/ } $res->headers->header('Set-Cookie')), '... which clears the cookie');
    is($hits->($A, $C), 0, 'no A -> C softlink');
    is($hits->($C, $A), 0, '... either way');
};

subtest 'the tidy-up redirect clears the cookie' => sub {
    my $res = $visit->("/node/$D?lastnode_id=$B", $A);
    is($res->code, 303, 'a link carrying ?lastnode_id is redirected to the clean URL');
    is($hits->($B, $D), 1, "the link's own lastnode_id made the softlink");
    is($hits->($A, $D), 0, '... not the cookie');
    my ($cleared) = grep { /^lastnode_id=;/ } $res->headers->header('Set-Cookie');
    ok($cleared, 'the redirect clears the lastnode_id cookie') or diag join(' | ', $res->headers->header('Set-Cookie'));
    like($cleared // '', qr/expires=\w{3}, \d\d-\w{3}-\d{4}/, '... by expiring it');
};

subtest 'the page says where a softlink from it starts' => sub {
    my $from = sub {
        my ($id, $as_guest) = @_;
        my $req = HTTP::Request::Common::GET("/api/pagestate?node_id=$id");
        $req->header(Cookie => $login) unless $as_guest;
        my $r = eval { decode_json($test->request($req)->content) } || {};
        return $r->{softlink_from} // ($r->{e2} || {})->{softlink_from};
    };
    is($from->($A), $A, 'an e2node: itself');
    is($from->($wu), $A, "a writeup: its e2node");
    is($from->($member->{node_id}) || 0, 0, 'a user page: nowhere');
    is($from->($A, 'guest') || 0, 0, 'nowhere for a guest');
};

subtest "a guest's click counts too, and nothing is kept about who made it" => sub {
    my $guest_id = $Everything::CONF->guest_user;
    my $kept = sub { $DB->sqlSelect('COUNT(*)', 'softlink_creation', "from_node=$_[0] AND to_node=$_[1]" . ($_[2] ? " AND creater_user_id=$_[2]" : '')) };
    my $guest_hits = sub { $DB->sqlSelect('hits', 'links', "from_node=$A AND to_node=$B AND linktype=" . int($Everything::CONF->guest_link)) || 0 };
    my $before = $hits->($A, $B);
    is($guest_hits->(), 0, 'no guest has been from A to B');
    my $res = $test->request(HTTP::Request::Common::GET("/node/$B", Cookie => "lastnode_id=$A"));
    is($res->code, 200, 'a guest reaches B having clicked from A');
    is($guest_hits->(), 1, "A -> B counts a hit on the guests' link");
    is($hits->($A, $B), $before, "... and none on the members' softlink");
    is($kept->($A, $B, $guest_id), 0, 'no record of it for the guest');
    cmp_ok($kept->($A, $B, $member->{node_id}), '>', 0, "the member's clicks were recorded");
};

subtest 'what can be bookmarked' => sub {
    my $node = $DB->getNodeById($A);
    ok($APP->node_by_id($A)->allows('bookmark'), 'an e2node can be');
    $DB->setNodeParam($node, 'disable_bookmark', 1);
    ok(!$APP->node_by_id($A)->allows('bookmark'), '... unless it has it turned off');
    $DB->setNodeParam($node, 'override_disable_bookmark', 1);
    ok($APP->node_by_id($A)->allows('bookmark'), '... and on again');
    $DB->deleteNodeParam($node, $_) for qw(disable_bookmark override_disable_bookmark);
};

done_testing();
