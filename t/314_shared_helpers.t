#!/usr/bin/perl -w
# Small helpers many pages lean on: notification links, table checking, whole-number
# parameters and flattening usergroups.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::Links;
use Everything::Markup;
use TestSeed;
use TestRoute;
use MockRequest;

initEverything 'everything';
my $APP  = $Everything::APP;
my $root = $DB->getNode('root', 'user');

subtest 'notification links say what they point at (#3916)' => sub {
    my $title = "Shared title $$ " . time;
    my $e2node = $DB->insertNode($title, 'e2node', $root, {}, 1);
    my $doc    = $DB->insertNode($title, 'document', $root, {}, 1);
    my $wu     = $DB->insertNode("$title (thing)", 'writeup', $root,
        { parent_e2node => $e2node, wrtype_writeuptype => $DB->getNode('thing', 'writeuptype')->{node_id} }, 1);

    is(Everything::Links->as_text($e2node), "[$title]", 'an e2node goes by its title');
    is(Everything::Links->as_text($doc), "[$title\[document]]", 'a document with the same title is told apart');
    is(Everything::Links->as_text($root->{node_id}), '[root[user]]', 'so is a user');
    is(Everything::Links->as_text($wu), "[$title\[by root]|$title (thing)]", 'a writeup goes by its e2node and author');
    is(Everything::Links->as_text(0), '', 'nothing for no node');
    is(Everything::Links->as_text(999_999_999), '', '... or one that is gone');

    $DB->nukeNode($DB->getNodeById($_, 'force'), -1, 1, 1) for $wu, $doc, $e2node;
};

subtest 'tables (#933)' => sub {
    my $inner = '<table><tr><td>in</td></tr></table>';
    my %good = (
        'a plain table'          => '<table border=1><tr><th>a</th></tr><tr><td>b</td></tr></table>',
        'a table in a cell'      => "<table><tr><td>$inner</td></tr></table>",
        'thead and tbody'        => '<table><thead><tr><th>a</th></tr></thead><tbody><tr><td>b</td></tr></tbody></table>',
        'no table at all'        => '<p>text</p>',
    );
    is(Everything::Markup->table_problem($good{$_}), '', $_) for sort keys %good;

    my %bad = (
        'an unclosed table'      => '<table><tr><td>a</td></tr>',
        'a cell outside a row'   => '<table><td>a</td></table>',
        'tags crossed'           => '<table><tr><td>a</tr></td></table>',
        'a stray closing tag'    => '</table>',
        'a table in a row'       => "<table><tr>$inner</tr></table>",
    );
    my @warned;
    local $SIG{__WARN__} = sub { push @warned, @_ };
    ok(Everything::Markup->table_problem($bad{$_}), "refused: $_") for sort keys %bad;
    is_deeply(\@warned, [], 'without warnings');
};

subtest 'int_param (#4456)' => sub {
    my %p = (n => '12', junk => 'abc', lead => '25fRY7', sqli => '1-1)) OR 1=1', neg => '-3', zero => '0', empty => '', big => '9' x 40);
    my $r = MockRequest->new(query_params => \%p);
    my @warned;
    local $SIG{__WARN__} = sub { push @warned, @_ };
    is($r->int_param('n', 50),       12, 'a number');
    is($r->int_param('lead', 50),    25, 'leading digits count, as with int()');
    is($r->int_param('sqli', 50),     1, '... whatever follows them');
    is($r->int_param('neg', 50),     -3, 'negative');
    is($r->int_param('junk', 50),    50, 'junk is the default');
    is($r->int_param('zero', 50),    50, 'so is zero');
    is($r->int_param('empty', 50),   50, '... and nothing');
    is($r->int_param('missing', 50), 50, '... and a missing one');
    is($r->int_param('missing'),      0, 'which is 0 unless given');
    like($r->int_param('big', 50), qr/\A[0-9]{15}\z/, 'a huge one stays a whole number');
    is_deeply(\@warned, [], 'without warnings');
};

# Built by hand: a loop must not be saved in the shared dev database
subtest 'a usergroup inside itself (#2972)' => sub {
    my $type = $DB->getType('usergroup');
    my $user = { node_id => 1, title => 'someone', type => $DB->getType('user') };
    my $a = { node_id => 900_000_001, title => 'a', type => $type };
    my $b = { node_id => 900_000_002, title => 'b', type => $type };
    $a->{group} = [$user, $a, $b];
    $b->{group} = [$a, $user];

    local $SIG{ALRM} = sub { die "still going round\n" };
    alarm 5;
    my $members = eval { $DB->flattenNodegroup($a) };
    my $error = $@;
    alarm 0;
    is($error, '', 'it comes to an end');
    is_deeply([map { $_->{title} } @{ $members || [] }], ['someone', 'someone'], '... with everyone in it');
    $_->{group} = [] for $a, $b;
};

subtest 'names in API paths are text, not bytes' => sub {
    plan skip_all => 'app.psgi unavailable' unless my $route = TestRoute->new($DB);
    my $r = $route->get(undef, '/api/user/available/caf%C3%A9xq');
    is($r->{username}, "caf\x{e9}xq", 'an accented name comes back as sent');
    is($route->get(undef, '/api/user/available/two%20words')->{username}, 'two words', 'so does one with a space');
};

subtest 'a stylesheet that is no theme gives the default one (#4672)' => sub {
    my $default = $APP->node_by_name($Everything::CONF->default_style, 'stylesheet');
    my $style = sub {
        my ($title) = @_;
        my $sheet = $DB->getNode($title, 'stylesheet') or return;
        my $user = $APP->node_by_name('normaluser9', 'user');
        local $user->VARS->{userstyle} = $sheet->{node_id};
        return $user->style->title;
    };
    is($style->('Deep Ice'), 'Deep Ice', 'a theme is used');
    foreach my $title (qw(basesheet print Responsive2)) {
        is($style->($title), $default->title, "$title is not");
    }

    my $choices = TestRoute->new($DB)->get($DB->getNode('normaluser9', 'user'), '/api/settings');
    my @offered = map { $_->{title} } @{ $choices->{availableStylesheets} || [] };
    ok((grep { $_ eq 'Deep Ice' } @offered), 'Settings offers themes');
    ok(!(grep { /^(?:basesheet|print|Responsive)/ } @offered), '... and only those') or diag("@offered");
};

done_testing();
