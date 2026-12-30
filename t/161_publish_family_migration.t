#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals ValuesAndExpressions)

#############################################################################
# 161_publish_family_migration.t
#
# Taking down a writeup that was blanked or whose e2node is going, and the accounts
# a member may publish as.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Application;
use TestSeed;

initEverything('development-docker');
ok($DB,  'DB connection');
ok($APP, 'APP object');

my $root = $DB->getNode('root', 'user');

#############################################################################
# unpublish: a published writeup -> draft, torn out of its e2node, with
# the author's XP/writeup-count docked. (Author self-removal path.)
#############################################################################
{
    my $author = TestSeed::make_user($DB, $APP, label => 'wauthor', experience => 1000, numwriteups => 1);
    my $ts = time();

    my $e2node_id = $DB->insertNode("Unpublish Target $ts", 'e2node', $root, { title => "Unpublish Target $ts" });
    my $e2node = $DB->getNodeById($e2node_id, 'force');
    my $wtype  = $DB->getNode('idea', 'writeuptype');
    my $wu_id  = $DB->insertNode("Unpublish Target $ts (idea)", 'writeup', $author, {
        parent_e2node      => $e2node_id,
        doctext            => 'soon to be unpublished',
        wrtype_writeuptype => $wtype->{node_id},
    });
    ok($wu_id, 'created a test writeup');
    $DB->insertIntoNodegroup($e2node, $root, $wu_id);
    $DB->sqlInsert('publish',    { publish_id => $wu_id, publisher => $author->{node_id} });
    $DB->sqlInsert('newwriteup', { node_id => $wu_id });

    my $exp_before = $DB->sqlSelect('experience', 'user', "user_id=$author->{node_id}");
    my $nw_before  = Everything::Settings->of($DB->getNodeById($author->{node_id}, 'force'))->{numwriteups} // 0;

    my $writeup = $DB->getNodeById($wu_id, 'force');
    my $ret = $APP->get_blessed_node($writeup)->unpublish($APP->node_by_id($author->{node_id}), 'test removal');
    is($ret, 1, 'unpublish says it worked');

    my $after = $DB->getNodeById($wu_id, 'force');
    is($after->{type}{title}, 'draft', 'writeup was converted to a draft');
    my $removed = $DB->getNode('removed', 'publication_status');
    is($after->{publication_status}, $removed->{node_id}, 'publication_status set to removed') if $removed;

    is($DB->sqlSelect('COUNT(*)', 'writeup', "writeup_id=$wu_id"), 0, 'writeup-table row deleted');
    is($DB->sqlSelect('COUNT(*)', 'publish', "publish_id=$wu_id"), 0, 'publish row deleted');
    is($DB->sqlSelect('COUNT(*)', 'newwriteup', "node_id=$wu_id"), 0, 'newwriteup row deleted');
    my $still_grouped = $DB->sqlSelect('COUNT(*)', 'nodegroup', "nodegroup_id=$e2node_id AND node_id=$wu_id");
    is($still_grouped, 0, 'writeup removed from the e2node nodegroup');

    my $exp_after = $DB->sqlSelect('experience', 'user', "user_id=$author->{node_id}");
    is($exp_after, $exp_before - 5, 'author XP docked by 5');
    # numwriteups is a vars string field; 0 round-trips as '' which == 0 numerically
    # (faithful to the legacy htmlcode), so compare numerically not stringwise.
    my $nw_after = Everything::Settings->of($DB->getNodeById($author->{node_id}, 'force'))->{numwriteups} || 0;
    cmp_ok($nw_after, '==', $nw_before - 1, 'author numwriteups decremented by 1');

    my $note = $DB->sqlSelect('COUNT(*)', 'nodenote', "nodenote_nodeid=$wu_id AND notetext LIKE '%Removed by%'");
    ok($note >= 1, 'a "Removed by ..." nodenote was added');

    # cleanup
    $DB->sqlDelete('nodenote', "nodenote_nodeid=$wu_id");
    $DB->nukeNode($DB->getNodeById($wu_id, 'force'), -1) if $DB->getNodeById($wu_id, 'force');
    $DB->nukeNode($DB->getNodeById($e2node_id, 'force'), -1) if $DB->getNodeById($e2node_id, 'force');
}

#############################################################################
# GET /api/drafts/publishas_options lists the accounts the user may publish as
#############################################################################
{
    package PA_Req; sub new { bless { u => $_[1] }, $_[0] } sub user { $_[0]->{u} }
}
{
    require Everything::API::drafts;
    my $api      = Everything::API::drafts->new();
    my $rootnode = $DB->getNode('root', 'user');
    my $req      = PA_Req->new( $APP->node_by_id($rootnode->{node_id}) );  # blessed, like prod

    my $r = $api->publishas_options($req);
    is($r->[0], $api->HTTP_OK, 'publishas_options endpoint returns 200');
    is($r->[1]{success}, 1, 'endpoint reports success');
    my @titles = map { $_->{title} } @{ $r->[1]{options} || [] };
    ok(scalar(@titles) >= 5, 'endpoint returns options for a blessed (prod-shaped) editor request user')
        or diag("got: @titles");
    ok((grep { $_ eq 'Klaproth' } @titles), 'endpoint includes an editor-only bot');
}

TestSeed::cleanup($DB);

done_testing();
