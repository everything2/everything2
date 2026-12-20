#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 303_insurance_ledger.t
#
# The publish table is the insurance ledger: a row means an editor insured
# the writeup, and publisher is that editor. Through app.psgi:
#
#   - publishing a draft (and an editor republishing a removed one) writes no
#     ledger row, so an editor's own writeups don't show in their Insured
#     Writeups;
#   - insuring records the insuring editor, even over a stale row left by
#     the author;
#   - uninsuring takes the writeup off the ledger and out of the list;
#   - a writeup that lost its draft row can still be insured.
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

my $APP     = $Everything::APP;
my $root    = $DB->getNode('root', 'user');
my $editor  = $DB->getNode('genericeditor', 'user');
my $insurer = $DB->getNode('e2e_editor', 'user');
my $thing   = $DB->getNode('thing', 'writeuptype');
my $private = $DB->getNode('private', 'publication_status');
my $removed = $DB->getNode('removed', 'publication_status');
my $insured = $DB->getNode('insured', 'publication_status');
my $list    = $DB->getNode('Your Insured Writeups', 'superdoc')
           || $DB->getNode('Your Insured Writeups', 'oppressor_superdoc');
plan skip_all => 'missing seed nodes' unless $editor && $insurer && $thing && $private && $removed && $insured && $list;

my $writer = TestSeed::make_user($DB, $APP, label => 'ledger-w', password => 'blah');
ok($APP->isEditor($editor) && $APP->isEditor($insurer) && !$APP->isEditor($writer), 'two editors and a member');

my $stamp = "Ledger $$ " . time();
my $max_seclog = int($DB->sqlSelect('MAX(seclog_id)', 'seclog') || 0);
my (@e2nodes, @drafts);
END {
    if ($DB) {
        $DB->sqlDelete('publish', "publish_id IN (" . join(',', @drafts) . ")") if @drafts;
        $DB->sqlDelete('nodenote', "nodenote_nodeid IN (" . join(',', @e2nodes) . ")") if @e2nodes;
        $DB->sqlDelete('seclog', "seclog_id > $max_seclog AND seclog_details LIKE " . $DB->quote("%$stamp%"));
        for my $id (reverse @drafts, @e2nodes) {
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
            $DB->sqlDelete('draft', "draft_id=$id");
        }
        TestSeed::cleanup($DB);
    }
}

my $request = sub {
    my ($user, $method, $path, $body) = @_;
    my $u = $DB->getNodeById($user->{node_id}, 'force');
    my %h = (Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}"));
    my $req = $method eq 'POST'
        ? HTTP::Request::Common::POST($path, %h, 'Content-Type' => 'application/json', Content => encode_json($body || {}))
        : HTTP::Request::Common::GET($path, %h);
    my $res = $test->request($req);
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
};

my $n = 0;
my $plant = sub {
    my ($author, $status) = @_;
    $n++;
    my $e2node = $DB->insertNode("$stamp e2node $n", 'e2node', $root, {}, 1);
    my $draft  = $DB->insertNode("$stamp draft $n", 'draft', $author,
        { doctext => "Ledger draft $n.", publication_status => ($status || $private)->{node_id} }, 1);
    push @e2nodes, $e2node;
    push @drafts, $draft;
    return ($draft, $e2node);
};
my $publish = sub {
    my ($author) = @_;
    my ($draft, $e2node) = $plant->($author);
    my $r = $request->($author, 'POST', "/api/drafts/$draft/publish",
        { parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id} });
    ok($r->{success}, "$author->{title} publishes a writeup") or diag explain $r;
    return $draft;
};
my $ledger   = sub { my ($wu) = @_; return $DB->sqlSelect('publisher', 'publish', "publish_id=$wu") };
my $status   = sub { my ($wu) = @_; return int($DB->sqlSelect('publication_status', 'draft', "draft_id=$wu") || 0) };
my $insure   = sub { my ($who, $wu) = @_; return $request->($who, 'POST', "/api/admin/writeup/$wu/insure") };
my $listed   = sub {
    my ($who, $wu) = @_;
    my $r = $request->($who, 'GET', "/api/pagestate?node_id=$list->{node_id}");
    return scalar grep { $_->{node_id} == $wu } @{ ($r->{contentData} || {})->{writeups} || [] };
};

subtest 'publishing writes no ledger row' => sub {
    my $wu = $publish->($editor);
    ok(!$ledger->($wu), 'there is no ledger row');
    ok(!$listed->($editor, $wu), "the editor's own writeup isn't in their Insured Writeups");
};

subtest 'republishing a removed draft writes no ledger row' => sub {
    my ($draft, $e2node) = $plant->($writer, $removed);
    my $r = $request->($editor, 'POST', "/api/drafts/$draft/republish",
        { e2node_id => $e2node, e2node_title => $DB->getNodeById($e2node)->{title}, wrtype_writeuptype => $thing->{node_id} });
    ok($r->{success}, 'an editor republishes it') or diag explain $r;
    ok(!$ledger->($draft), 'there is no ledger row');
};

subtest 'insuring records the insuring editor' => sub {
    my $wu = $publish->($writer);
    # A row an older publish left behind, naming the author
    $DB->sqlDelete('publish', "publish_id=$wu");
    $DB->sqlInsert('publish', { publish_id => $wu, publisher => $writer->{node_id} });

    my $r = $insure->($insurer, $wu);
    ok($r->{success}, 'an editor insures it') or diag explain $r;
    is($r->{action}, 'insured', '... it is insured');
    is($status->($wu), $insured->{node_id}, '... in its draft row');
    is($ledger->($wu), $insurer->{node_id}, 'the ledger names the insuring editor, not the author');
    ok($listed->($insurer, $wu), "it's in their Insured Writeups");

    $r = $insure->($insurer, $wu);
    is($r->{action}, 'uninsured', 'insuring again uninsures it');
    is($status->($wu), 0, '... in its draft row');
    ok(!$ledger->($wu), '... and takes it off the ledger');
    ok(!$listed->($insurer, $wu), '... and out of their Insured Writeups');
};

subtest 'a writeup without its draft row can be insured' => sub {
    my $wu = $publish->($writer);
    $DB->sqlDelete('draft', "draft_id=$wu");
    $DB->getCache->incrementGlobalVersion($DB->getNodeById($wu, 'force'));

    my $r = $insure->($insurer, $wu);
    ok($r->{success}, 'an editor insures it') or diag explain $r;
    is($status->($wu), $insured->{node_id}, 'and it is insured');
    is($ledger->($wu), $insurer->{node_id}, '... by them');
};

subtest "Insured Writeups lists only what's still insured" => sub {
    my $wu = $publish->($writer);
    # A ledger row naming the editor on a writeup that isn't insured
    $DB->sqlDelete('publish', "publish_id=$wu");
    $DB->sqlInsert('publish', { publish_id => $wu, publisher => $insurer->{node_id} });
    ok(!$listed->($insurer, $wu), "it isn't listed");
};

done_testing();
