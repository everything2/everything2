#!/usr/bin/perl -w
# What Recent Node Notes counts as written by the site itself (#4389): tells
# auto-generated lifecycle breadcrumbs (publish/unpublish/remove/insure/create/
# review) vs genuine editorial feedback, so Recent Node Notes can hide/badge the
# noise. The breadcrumbs are attributed to the acting user, so the plain
# "noter_user != 0" system filter misses them; this classifier catches them.
use strict;
use warnings;

## no critic (RegularExpressions ValuesAndExpressions ProhibitInterpolationOfLiterals)

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::API::recent_node_notes;

initEverything('development-docker');
ok($APP, 'Application object created');

# --- Auto-generated lifecycle breadcrumbs -> lifecycle (mirror the
#     add_note calls in the draft, writeup and node_forward classes) ---
my @lifecycle = (
    'Published from draft',
    'Republished writeup by SomeAuthor',
    'Returned to drafts',
    'Returned to drafts by author',
    'Removed: spam',
    'Removed by root: duplicate',
    'Insured',
    'Uninsured',
    'Created by [bob[user]]',
    'author requested review',
);
ok(Everything::API::recent_node_notes::_is_automatic($_), "lifecycle breadcrumb: $_") for @lifecycle;

# --- Genuine editorial feedback -> NOT lifecycle ---
my @editorial = (
    'Needs a stronger lede.',
    'Great writeup -- fixed a typo for you.',
    'Please add sources before this can be published.',
    'I published this myself, looks good',   # mentions publish but is prose
);
ok(!Everything::API::recent_node_notes::_is_automatic($_), "editorial feedback: $_") for @editorial;

ok(!Everything::API::recent_node_notes::_is_automatic(undef), 'undef notetext is not lifecycle (no warning)');
ok(!Everything::API::recent_node_notes::_is_automatic(''),    'empty notetext is not lifecycle');

# --- SQL companion used for paged filtering ---
my $sql = Everything::API::recent_node_notes::_editorial_sql($DB);
like($sql, qr/notetext NOT REGEXP/, 'editorial SQL excludes via NOT REGEXP');
like($sql, qr/Published from draft/, 'editorial SQL references the breadcrumb patterns');

# Both ways of asking agree
for my $note (@lifecycle, @editorial) {
    is($DB->{dbh}->selectrow_array("SELECT 1 FROM (SELECT ? AS notetext) AS note WHERE $sql", undef, $note) ? 0 : 1,
        Everything::API::recent_node_notes::_is_automatic($note), "the database agrees: $note");
}

done_testing;
