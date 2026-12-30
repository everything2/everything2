#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals ValuesAndExpressions)

#############################################################################
# 162_final_htmlcode_migration.t
#
# Covers the final htmlcode tranche migrated into Everything::Application (#4358):
#   * Everything::Notelet->screen  (was the screenNotelet htmlcode)
#   * Everything::AtomFeed (was atomiseNode and userAtomFeed)
# addNotification was a pass-through to the existing add_notification; urlToNode
# was dead.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use TestSeed;
use Everything::AtomFeed;
use Everything::Notelet;

initEverything('development-docker');
ok($DB,  'DB connection');
ok($APP, 'APP object');

my $root = $DB->getNode('root', 'user');

#############################################################################
# Everything::Notelet->screen: length-limits by level, strips comments + <script>, writes
# $vars->{noteletScreened} (or clears it when empty). Mutates $vars in place.
#############################################################################
{
    my $u = TestSeed::make_user($DB, $APP, label => 'notelet');
    my $member = $APP->node_by_id($u->{node_id});

    my $vars = { noteletRaw => '<b>keep me</b><script>evil()</script><!-- secret -->' };
    Everything::Notelet->screen($member, $vars);
    ok($vars->{noteletScreened}, 'it sets noteletScreened');
    unlike($vars->{noteletScreened}, qr/<script/i, 'strips <script> tags');
    unlike($vars->{noteletScreened}, qr/secret/,    'strips HTML comments');
    like($vars->{noteletScreened},   qr/keep me/,   'keeps allowed content');

    # length cap (a low-level user caps at 500)
    my $big = { noteletRaw => ('a' x 600) };
    Everything::Notelet->screen($member, $big);
    is(length($big->{noteletScreened}), 500, 'length capped to 500 for a base-level user');

    # empty input clears noteletScreened
    my $empty = { noteletRaw => '' };
    Everything::Notelet->screen($member, $empty);
    ok(!exists $empty->{noteletScreened}, 'empty raw clears noteletScreened');
}

#############################################################################
# Everything::AtomFeed: Atom <entry>/<feed> rendering for the feeds.
#############################################################################
{
    my $author = TestSeed::make_user($DB, $APP, label => 'atomauth');
    my $ts = time();

    my $e2node_id = $DB->insertNode("Atom Target $ts", 'e2node', $root, { title => "Atom Target $ts" });
    my $wtype  = $DB->getNode('idea', 'writeuptype');
    my $wu_id  = $DB->insertNode("Atom Target $ts (idea)", 'writeup', $author, {
        parent_e2node      => $e2node_id,
        doctext            => 'Hello [world] from the atom test.',
        wrtype_writeuptype => $wtype->{node_id},
    });
    ok($wu_id, 'created a test writeup');
    $DB->sqlUpdate('writeup', { publishtime => '2021-05-05 12:00:00' }, "writeup_id=$wu_id");

    my $feed = do {
        $DB->getNodeById($wu_id, 'force');
        Everything::AtomFeed->by_user($APP->node_by_id($author->{node_id}));
    };
    like($feed, qr/<feed.*<entry>.*<title>/s,      'a feed with an entry');
    like($feed, qr{<content type="html">&lt;p&gt;Hello &lt;a href=&quot;/title/world&quot;&gt;world&lt;/a&gt; from}, 'its text as HTML, with its links');
    like($feed, qr/<updated>2021-05-05T12:00:00Z/, 'feed <updated> derives from publishtime');

    my $noatoms = TestSeed::make_user($DB, $APP, label => 'noatoms');
    is(Everything::AtomFeed->by_user($APP->node_by_id($noatoms->{node_id})), undef, 'nothing for a user with no writeups');

    # cleanup
    $DB->nukeNode($DB->getNodeById($wu_id, 'force'), -1, 1)     if $DB->getNodeById($wu_id, 'force');
    $DB->nukeNode($DB->getNodeById($e2node_id, 'force'), -1, 1) if $DB->getNodeById($e2node_id, 'force');
}

TestSeed::cleanup($DB);

done_testing();
