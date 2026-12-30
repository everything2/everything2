#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 305_hidden_writeups.t
#
# An e2node page leaves out the writeups its viewer asked not to see, sending
# only hidden_count (nothing about which or why) for "N writeups hidden"; "show"
# fetches them all from GET /api/e2node/:id/writeups:
#
#   - writeups by authors in the viewer's Pit of Abomination;
#   - writeups at or below the viewer's reputation threshold:
#     repThreshold unset = the site default (-8, guests too), 'none' = never,
#     a number = that number;
#   - never the viewer's own writeups.
#
# The threshold is a working preference again: negative numbers save, ''
# goes back to the site default, junk is refused.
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

my $viewer  = TestSeed::make_user($DB, $APP, label => 'hw-v', password => 'blah');
my $abom    = TestSeed::make_user($DB, $APP, label => 'hw-a');
my $sunk    = TestSeed::make_user($DB, $APP, label => 'hw-l');
my $edge    = TestSeed::make_user($DB, $APP, label => 'hw-e');
my $fine    = TestSeed::make_user($DB, $APP, label => 'hw-f');
ok($viewer && $abom && $sunk && $edge && $fine, 'a viewer and four authors');

my $stamp = "Hidden writeups $$ " . time();
my $e2node = $DB->insertNode($stamp, 'e2node', $root, {}, 1);
my %wu;
for my $w (['abom', $abom, 5], ['sunk', $sunk, -10], ['edge', $edge, -8], ['fine', $fine, 0], ['own', $viewer, -20]) {
    my ($key, $author, $rep) = @$w;
    $wu{$key} = $DB->insertNode("$stamp ($key)", 'writeup', $author,
        { parent_e2node => $e2node, doctext => "A $key writeup.", wrtype_writeuptype => $thing->{node_id} }, 1);
    my $n = $DB->getNodeById($wu{$key}, 'force');
    $n->{reputation} = $rep;
    $DB->updateNode($n, -1, undef, 1);
    $DB->insertIntoNodegroup($DB->getNodeById($e2node, 'force'), -1, $wu{$key});
}

END {
    if ($DB) {
        for my $id (values(%wu), $e2node) {
            next unless $id;
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my $login = do {
    my $u = $DB->getNodeById($viewer->{node_id}, 'force');
    $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
};

my $set_vars = sub {
    my (%kv) = @_;
    my $u = $DB->getNodeById($viewer->{node_id}, 'force');
    my $v = Everything::Settings->of($u);
    for my $k (keys %kv) {
        if (defined $kv{$k}) { $v->{$k} = $kv{$k} } else { delete $v->{$k} }
    }
    Everything::Settings->save($u, $v);
};

# { wu key => 1 hidden / 0 shown } as the page sends it; also no reason is ever sent
# { wu key => 1 hidden / 0 shown } as the page sends it. A hidden writeup isn't in
# the payload at all (not even its text), and hidden_count says how many are missing.
my $hidden = sub {
    my ($as_guest) = @_;
    my $req = HTTP::Request::Common::GET("/api/pagestate?node_id=$e2node");
    $req->header(Cookie => $login) unless $as_guest;
    my $raw = $test->request($req)->content;
    my $r = eval { decode_json($raw) } || {};
    my $e2 = $r->{contentData} ? $r : ($r->{e2} || {});
    my $node = ($e2->{contentData} || {})->{e2node} || {};
    my %sent = map { $_->{node_id} => 1 } @{ $node->{group} || [] };
    my $h = { map { $_ => ($sent{$wu{$_}} ? 0 : 1) } keys %wu };
    my $missing = grep { $h->{$_} } keys %$h;
    is($node->{hidden_count} || 0, $missing, "hidden_count is the number left out ($missing)");
    # (The page's meta description is the e2node's best-rated writeup for search
    # engines, whoever is viewing, so look in the e2node data, not the whole page.)
    my $node_json = encode_json($node);
    for my $key (grep { $h->{$_} } keys %$h) {
        unlike($node_json, qr/A \Q$key\E writeup\./, "the $key writeup's text isn't sent");
    }
    return $h;
};

subtest 'site default threshold and the Pit of Abomination' => sub {
    $set_vars->(unfavoriteusers => "$abom->{node_id}", repThreshold => undef);
    my $h = $hidden->();
    is($h->{abom}, 1, 'an abominated author is hidden');
    is($h->{sunk}, 1, 'a writeup below the site default (-8) is hidden');
    is($h->{edge}, 1, '... and one at it');
    is($h->{fine}, 0, 'an ordinary writeup is shown');
    is($h->{own}, 0, "the viewer's own writeup is shown, whatever its reputation");
};

subtest "repThreshold 'none' never hides for reputation" => sub {
    $set_vars->(repThreshold => 'none');
    my $h = $hidden->();
    is($h->{sunk}, 0, 'the low writeup is shown');
    is($h->{edge}, 0, '... and the one at -8');
    is($h->{abom}, 1, 'abominations still apply');
};

subtest 'a numeric repThreshold' => sub {
    $set_vars->(repThreshold => '-10');
    my $h = $hidden->();
    is($h->{sunk}, 1, 'a writeup at the threshold is hidden');
    is($h->{edge}, 0, 'one above it is shown');

    $set_vars->(repThreshold => '-12');
    is($hidden->()->{sunk}, 0, 'lower the threshold and it is shown');

    $set_vars->(repThreshold => '', unfavoriteusers => undef);
    $h = $hidden->();
    is($h->{fine}, 1, 'a blank threshold (the old form saving 0) hides reputation 0');
    is($h->{abom}, 0, 'no abominations, nothing hidden for them');
    $set_vars->(repThreshold => undef);
};

subtest 'guests get the site default' => sub {
    my $h = $hidden->('guest');
    is($h->{sunk}, 1, 'low reputation is hidden for a guest');
    is($h->{fine}, 0, 'an ordinary writeup is shown');
    is($h->{own}, 1, "a guest isn't anyone's author");
};

subtest '"show" fetches every writeup from /api/e2node/:id/writeups' => sub {
    $set_vars->(unfavoriteusers => "$abom->{node_id}", repThreshold => undef);
    my $fetch = sub {
        my ($id, $as_guest) = @_;
        my $req = HTTP::Request::Common::GET("/api/e2node/$id/writeups");
        $req->header(Cookie => $login) unless $as_guest;
        my $res = $test->request($req);
        return ($res->code, eval { decode_json($res->content) } || {});
    };

    my ($code, $r) = $fetch->($e2node);
    is($code, 200, 'the member asks for them');
    is($r->{success}, 1, '... successfully');
    is_deeply([sort map { $_->{node_id} } @{ $r->{group} || [] }], [sort { $a <=> $b } values %wu],
        '... and gets every writeup, the hidden ones too');
    ok(!grep({ $_->{hidden} } @{ $r->{group} || [] }), '... none of them marked');

    ($code, $r) = $fetch->($e2node, 'guest');
    is(scalar(@{ $r->{group} || [] }), scalar(keys %wu), 'a guest can ask too (the writeups are public)');

    ($code, $r) = $fetch->($viewer->{node_id});
    is($code, 200, 'asking about something that is not an e2node is still a 200');
    is($r->{success}, 0, '... with success 0');
    ok(!$r->{group}, '... and nothing in it');
    $set_vars->(unfavoriteusers => undef);
};

subtest 'the threshold saves through /api/preferences/set' => sub {
    my $save = sub {
        my ($value) = @_;
        my $req = HTTP::Request::Common::POST('/api/preferences/set',
            Cookie => $login, 'Content-Type' => 'application/json', Content => encode_json({ repThreshold => $value }));
        return eval { decode_json($test->request($req)->content) } || {};
    };
    my $stored = sub { Everything::Settings->of($DB->getNodeById($viewer->{node_id}, 'force'))->{repThreshold} };

    is($save->('-5')->{repThreshold}, '-5', 'a negative threshold is accepted');
    is($stored->(), '-5', '... and stored');
    is($hidden->()->{edge}, 1, '... and used');

    is($save->('none')->{repThreshold}, 'none', "'none' is accepted");
    is($save->('')->{repThreshold}, '', "'' is accepted");
    ok(!defined $stored->(), '... and goes back to the site default');

    is($save->('-5; x')->{success}, 0, 'junk is refused');
    ok(!defined $stored->(), '... and nothing is stored');
};

done_testing();
