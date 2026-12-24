#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 350_search_box_lastnode.t
#
# The search box starts with the title of the e2node a member came from, so
# they can go back and softlink the other way (#4030). The page carries it as
# e2.lastnode_title, through app.psgi:
#
#   - after a click (the lastnode_id cookie), and after a search or link with
#     ?lastnode_id, which is redirected to the e2node's own URL;
#   - not when the member came any other way, even if they followed a link to
#     the same e2node some time ago;
#   - never for a guest, and only ever an e2node's title.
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

my $APP    = $Everything::APP;
my $root   = $DB->getNode('root', 'user');
my $member = TestSeed::make_user($DB, $APP, label => 'searchbox', password => 'blah');
ok($member, 'a member');

my $stamp = "Search box $$ " . time();
my %title = (A => "$stamp caf\x{e9} \x{2603} & <A>", B => "$stamp B", C => "$stamp C");
my %id = map { $_ => $DB->insertNode($title{$_}, 'e2node', $root, {}, 1) } sort keys %title;
my $document = $DB->insertNode("$stamp document", 'document', $root, {}, 1);

END {
    if ($DB) {
        my $in = join(',', values %id);
        $DB->sqlDelete('links', "from_node IN ($in) OR to_node IN ($in)");
        $DB->sqlDelete('softlink_creation', "from_node IN ($in) OR to_node IN ($in)");
        for my $nid ($document, values %id) {
            my $n = $DB->getNodeById($nid, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my $login = do {
    my $u = $DB->getNodeById($member->{node_id}, 'force');
    $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
};
# Load a page as a browser would (following the redirect), and return its e2 data
my $page = sub {
    my ($path, %opt) = @_;
    my $cookie = join '; ', ($opt{guest} ? () : $login), ($opt{clicked_from} ? "lastnode_id=$opt{clicked_from}" : ());
    my $res = $test->request(HTTP::Request::Common::GET($path, Cookie => $cookie));
    if ($res->code == 303) {
        (my $next = $res->header('Location')) =~ s{^https?://[^/]+}{};
        $res = $test->request(HTTP::Request::Common::GET($next, Cookie => $opt{guest} ? '' : $login));
    }
    is($res->code, 200, "$path loads");
    my ($json) = $res->content =~ m{<script id="nodeinfojson"[^>]*>e2 = (.*?)</script>}s;
    return eval { decode_json($json // '{}') } || {};
};

# A click counts for a minute
my $ten_minutes_pass = sub {
    $DB->sqlUpdate('softlink_creation', { -create_time => 'NOW() - INTERVAL 10 MINUTE' },
        "creater_user_id=$member->{node_id}");
};

subtest 'the page a member reaches from an e2node names that e2node' => sub {
    my $e2 = $page->("/node/$id{B}", clicked_from => $id{A});
    is($e2->{node_id}, $id{B}, 'a click from A reaches B');
    is($e2->{lastnode_title}, $title{A}, '... which has the title of A');

    $e2 = $page->("/?node_id=$id{C}&lastnode_id=$id{A}");
    is($e2->{node_id}, $id{C}, 'a search from A reaches C, by way of the redirect');
    is($e2->{lastnode_title}, $title{A}, '... which has the title of A');
};

subtest 'coming any other way names nothing' => sub {
    $ten_minutes_pass->();
    is($page->("/node/$id{B}")->{lastnode_title}, undef, 'B again by its address, ten minutes after the click');
    is($page->("/node/$id{A}")->{lastnode_title}, undef, 'an e2node never reached by a link');
};

subtest 'the most recent of two quick visits counts' => sub {
    $page->("/node/$id{B}", clicked_from => $id{A});
    is($page->("/?node_id=$id{B}&lastnode_id=$id{C}")->{lastnode_title}, $title{C}, 'to B from A, then from C');
};

subtest 'only e2nodes, and only for members' => sub {
    $ten_minutes_pass->();
    is($page->("/node/$id{B}", clicked_from => $document)->{lastnode_title}, undef, 'a document is not named');
    is($page->("/node/$id{B}", clicked_from => $id{A}, guest => 1)->{lastnode_title}, undef, 'nothing for a guest');

    my $res = $test->request(HTTP::Request::Common::GET(
        "/api/pagestate?node_id=$id{B}&softlinkedFrom=$document", Cookie => $login));
    unlike($res->content, qr/\Q$stamp\E document/, 'asking for one by id does not name it either');
};

done_testing();
