#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 309_category_edit_rights.t
#
# Who can edit a category (#4937), through /api/category and its pages:
#   - editors: every one;
#   - otherwise its maintainer, or a member of the usergroup that maintains it;
#   - a public one (maintained by Guest User): editors only, though any member
#     can still add entries to it.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use TestSeed;
use TestRoute;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => "app.psgi unavailable";
my $APP   = $Everything::APP;
my $root  = $DB->getNode('root', 'user');

my $editor = $DB->getNode('genericeditor', 'user');
my $guest  = $DB->getNodeById($Everything::CONF->guest_user);
my $owner  = TestSeed::make_user($DB, $APP, label => 'cat-o', experience => 5000, numwriteups => 50, password => 'blah');
my $member = TestSeed::make_user($DB, $APP, label => 'cat-m', experience => 5000, numwriteups => 50, password => 'blah');
my $other  = TestSeed::make_user($DB, $APP, label => 'cat-x', experience => 5000, numwriteups => 50, password => 'blah');
ok($owner && $member && $other && $APP->get_blessed_node($editor)->is_editor && !$APP->get_blessed_node($editor)->is_admin, 'an editor and three members');

my $stamp = "Category rights $$ " . time();
my %who = (editor => $editor, owner => $owner, member => $member, other => $other);
my $group = $DB->insertNode("$stamp group", 'usergroup', $root, {}, 1);
$DB->insertIntoNodegroup($DB->getNodeById($group, 'force'), -1, $member->{node_id});
my $entry = $DB->insertNode("$stamp entry", 'e2node', $root, {}, 1);
my %cat = (
    owned   => $DB->insertNode("$stamp owned",  'category', $owner->{node_id}, { doctext => 'before' }, 1),
    group   => $DB->insertNode("$stamp group's", 'category', $group,           { doctext => 'before' }, 1),
    public  => $DB->insertNode("$stamp public", 'category', $guest->{node_id}, { doctext => 'before' }, 1),
);
END {
    if ($DB) {
        for my $id (values(%cat), $entry, $group) {
            next unless $id;
            $DB->sqlDelete('links', "from_node=$id OR to_node=$id");
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my %expect = (
    owned  => { editor => 1, owner => 1, member => 0, other => 0 },
    group  => { editor => 1, owner => 0, member => 1, other => 0 },
    public => { editor => 1, owner => 0, member => 0, other => 0 },
);
my $linktype = $DB->getNode('category', 'linktype')->{node_id};

for my $kind (sort keys %expect) {
    subtest "$kind category" => sub {
        for my $role (sort keys %who) {
            my ($id, $user, $may) = ($cat{$kind}, $who{$role}, $expect{$kind}{$role});
            my $can = $may ? 'can' : "can't";

            is($route->page($user, $id)->{can_edit} ? 1 : 0, $may, "$role $can edit, says its page");

            my $r = $route->post($user, '/api/category/update', { node_id => $id, doctext => "by $role" });
            is($route->status, 200, '... HTTP 200');
            is($r->{success} ? 1 : 0, $may, "... $can change the description");
            is($DB->sqlSelect('doctext', 'document', "document_id=$id") eq "by $role" ? 1 : 0, $may, '... which is what is stored');

            $DB->sqlDelete('links', "from_node=$id AND linktype=$linktype");
            $DB->sqlInsert('links', { from_node => $id, to_node => $entry, linktype => $linktype });
            $r = $route->post($user, '/api/category/remove_member', { node_id => $id, member_id => $entry });
            is($r->{success} ? 1 : 0, $may, "... $can take an entry out") or diag explain $r;
        }
    };
}

subtest 'adding to a public category stays open' => sub {
    $DB->sqlDelete('links', "from_node=$cat{public} AND linktype=$linktype");
    my $r = $route->post($other, '/api/category/add_member', { category_id => $cat{public}, node_id => $entry });
    ok($r->{success}, 'any member can add an entry') or diag explain $r;
};

subtest 'guests' => sub {
    ok(!$route->page(undef, $cat{public})->{can_edit}, "a guest can't edit a public category, though Guest User maintains it");
    is($route->post(undef, '/api/category/update', { node_id => $cat{public}, doctext => 'by a guest' })->{success} ? 1 : 0, 0,
        '... and is refused');
};

done_testing();
