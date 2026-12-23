#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 315_staff_pages_and_apis.t
#
# A node's type says who a page is for: restricted_superdoc is for admins,
# oppressor_superdoc for editors. As page logic moves from controllers into APIs,
# each API has to ask the same question again (#4953), because it can be called
# without the page. This checks both halves for every such page, through app.psgi:
#
#   1. every staff page: its audience gets it, everyone below gets none of it
#   2. every API behind them: its audience gets past the gate, everyone below
#      is told it isn't theirs
#
# Moving another staff page to an API? Add the API to the table below.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestRoute;

initEverything('development-docker');
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my %who = (guest => undef, member => 'normaluser1', chanop => 'genericchanop', editor => 'genericeditor', admin => 'root');
$_ = $_ && $DB->getNode($_, 'user')->{node_id} for values %who;
my @ladder = qw(guest member chanop editor admin);

# --- 1. the pages --------------------------------------------------------------------
my %audience = (restricted_superdoc => ['admin'], oppressor_superdoc => ['editor', 'admin']);
for my $type (sort keys %audience) {
    my %let_in = map { $_ => 1 } @{ $audience{$type} };
    my $csr = $DB->sqlSelectMany('node_id, title', 'node', 'type_nodetype=' . $DB->getType($type)->{node_id}, 'ORDER BY title');
    my @pages;
    while (my $row = $csr->fetchrow_hashref) { push @pages, $row }
    cmp_ok(scalar(@pages), '>', 10, "there are $type pages to check");

    for my $page (@pages) {
        my @wrong;
        for my $role (@ladder) {
            my $r = $route->get($who{$role}, "/api/pagestate?node_id=$page->{node_id}");
            my $got = ($r->{node} && $r->{node}{node_id} == $page->{node_id} && $r->{contentData}{type}) ? 1 : 0;
            push @wrong, $role . ($got ? ' gets it' : " doesn't get it") if $got != ($let_in{$role} // 0);
        }
        is("@wrong", '', "$type: $page->{title}");
    }
}

# --- 2. the APIs behind them ---------------------------------------------------------
# Called with nothing in the body: whoever it's for is told what's missing (or gets the list),
# everyone else is told it isn't for them.
my $refusal = qr/\A(?:guest|permission|admin|editor|unauthorized)\z|(?:Editors|Admins|Administrators) only|restricted to|access required|Access denied|Permission denied|Login required|HTTP 401|Only administrators|Hands off the bear|not yet learned that spell|Easter Bunny/i;

my @apis = (
    # editors' tools
    (map { [ $_, 'editor' ] } (
        'POST /api/admin/remove_writeups',
        'GET /api/content_reports',
        'POST /api/costumes/remove',
        'GET /api/everything_s_best_writeups',
        'GET /api/homenode_inspector',
        'GET /api/writeup_reparent',
        'POST /api/writeup_reparent/reparent',
        'POST /api/e2nodes/bulk-rename',
        'POST /api/renunciation/nodes',
        'POST /api/renunciation/transfer',
        'POST /api/nodeshells/delete',
        'POST /api/websterbless/bless',
        'POST /api/superbless/grant_gp',
        'GET /api/list_nodes/list',
        'POST /api/userimages/approve',
        'POST /api/userimages/delete',
    )),
    # admins' tools
    (map { [ $_, 'admin' ] } (
        'GET /api/everything_publication_directory',    # and members of thepub
        'POST /api/oracle/setvar',
        'POST /api/easter_eggs/bestow',
        'POST /api/superbless/fiery_hug',
        'POST /api/superbless/grant_cools',
        'POST /api/superbless/grant_xp',
        'POST /api/teddybear/hug',
        'GET /api/caja_de_arena',
        'POST /api/resurrect/node',
        'GET /api/everything_statistics',
        'GET /api/everything_s_richest_noders',
        'POST /api/feed_edb/borg',
        'POST /api/ip_blacklist/add',
        'POST /api/ip_blacklist/remove',
        'GET /api/ip_hunter',
        'POST /api/nodeforbiddance/forbid',
        'POST /api/nodeforbiddance/unforbid',
        'GET /api/node_notes_by_editor',
        'GET /api/node_parameter',
        'POST /api/node_parameter/set',
        'POST /api/node_parameter/delete',
        'POST /api/nodetype_changer/lookup',
        'POST /api/nodetype_changer/change',
        'POST /api/sqlprompt/query',
        'POST /api/borgclinic/setborg',
        'POST /api/admin/users/cleanup',
        'POST /api/the_tokenator/tokenate',
        'GET /api/user_statistics',
        'POST /api/usergroup_message_archive_manager/apply',
        'GET /api/voting_data',
        'GET /api/who_killed_what',
    )),
);

for my $case (@apis) {
    my ($api, $from) = @$case;
    my ($method, $path) = split / /, $api;
    my $rank = 0;
    my %rank = map { $_ => $rank++ } @ladder;
    my @wrong;
    for my $role (@ladder) {
        my $r = $method eq 'GET' ? $route->get($who{$role}, $path) : $route->post($who{$role}, $path, {});
        my $said = $r->{state} // $r->{error} // '';
        my $refused = $said =~ $refusal ? 1 : 0;
        push @wrong, "$role: " . ($said || 'let in') if $refused != ($rank{$role} < $rank{$from} ? 1 : 0);
        push @wrong, "$role: refused, but told it worked" if $refused && $r->{success};
    }
    is(join('; ', @wrong), '', "$api is for ${from}s");
}

done_testing();
