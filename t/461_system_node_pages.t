#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 461_system_node_pages.t
#
# The pages of the nodes the site is built from (settings, database tables, stored
# data, containers, schemas, stylesheets, notifications, achievements, nodegroups,
# mail): who may look inside each, and what the page is given to show.
#############################################################################
use strict;
use warnings;
use utf8;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use JSON;
use Everything;
use PageTest;

my $t = PageTest->new('system') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $GONE = 2_000_000_001;    # no such node

my $maker = $t->member();
$t->someone(developer => $DB->getNode('genericdev', 'user')->{node_id});

my $long = join '', map { "line $_\n" } 1 .. 400;    # more than any preview shows
my %node = (
    setting      => $t->node('setting',      'setting',      undef,  { vars => 'zebra=stripes&apple=red%20%26%20green' }),
    dbtable      => $DB->getNode('node', 'dbtable')->{node_id},
    datastash    => $t->node('stash',        'datastash',    undef,  { vars => '[{"title":"one"},{"title":"two"}]' }),
    container    => $t->node('container',    'container',    $maker, { context => $long }),
    schema       => $t->node('schema',       'schema',       $maker, { doctext => '<schema/>', schema_extends => $DB->getType('e2node')->{node_id} }),
    achievement  => $t->node('achievement',  'achievement',  undef,  { display => '<b>Well done</b>', achievement_type => 'reputation', subtype => 'wu', achievement_still_available => 1 }),
    stylesheet   => $t->node('stylesheet',   'stylesheet',   $maker, { doctext => "body {\n  color: red;\n}\n" }),
    notification => $t->node('notification', 'notification', undef,  { description => 'Something happened', hourLimit => 12, code => $long, invalid_check => 'return 0;' }),
    nodegroup    => $t->node('nodegroup',    'nodegroup',    undef),
    mail         => $t->node('mail',         'mail',         $maker, { doctext => 'Dear member', from_address => 'help@example.com' }),
);
$t->at_end(sub { $DB->sqlDelete('nodeparam', "node_id=$node{stylesheet}") });

my $EVERYONE   = 'guest member developer editor admin';
my $DEVELOPERS = 'developer admin';
# Who reads each
my %READ_BY = (
    setting => 'admin', dbtable => 'admin', datastash => 'admin',
    container => $DEVELOPERS, achievement => $DEVELOPERS,
    schema => $EVERYONE, stylesheet => $EVERYONE, notification => $EVERYONE, nodegroup => $EVERYONE, mail => $EVERYONE,
);

subtest 'who looks inside each, and who may change it' => sub {
    for my $type (sort keys %READ_BY) {
        is($t->who_gets($node{$type}, 'display', $type), $READ_BY{$type}, "$type: read by $READ_BY{$type}");
        next if $type eq 'setting';    # has a form of its own, below
        is($t->who_gets($node{$type}, 'edit', 'basicedit'), 'admin', "$type: changed by admins");
    }
};

subtest 'nobody turned away is told what is inside' => sub {
    my %secret = (setting => 'zebra', dbtable => 'type_nodetype', datastash => '"two"', container => 'line 1', achievement => 'Well done');
    for my $type (sort keys %secret) {
        for my $name (grep { my $n = $_; !grep { $_ eq $n } split / /, $READ_BY{$type} } qw(guest member developer editor)) {
            my $got = $t->data($name, $node{$type});
            ok(($got->{type} // '') eq 'permission_denied' || ($got->{redirect} // '') eq '/node/' . $Everything::CONF->permission_denied,
                "$type: a $name gets Permission Denied") or diag explain $got;
            unlike(encode_json($got), qr/\Q$secret{$type}\E/, 'and none of it');
        }
    }
};

subtest 'a setting' => sub {
    my %shown = ('setting.node_id' => $node{setting}, 'setting.title' => $t->title($node{setting}), 'setting.vars_count' => 2,
        'setting.vars' => [ { key => 'apple', value => 'red & green' }, { key => 'zebra', value => 'stripes' } ]);
    $t->sends(admin => $node{setting}, 'display', { %shown, displaytype => 'display' }, 'its keys in order, with their values as they were saved');
    is($t->who_gets($node{setting}, 'edit', 'setting'), 'admin', 'admins get the form');
    $t->sends(admin => $node{setting}, 'edit', { %shown, displaytype => 'edit' }, 'which starts with the same');

    $t->sends(admin => $t->node('empty setting', 'setting'), 'display', { 'setting.vars' => [], 'setting.vars_count' => 0 }, 'one with nothing in it');
};

subtest 'a database table' => sub {
    my $shown = $t->data(admin => $node{dbtable});
    $t->has($shown, { 'table.name' => 'node', 'table.engine' => 'InnoDB', 'table.node_id' => $node{dbtable} }, 'which table it is');
    my ($id)    = grep { $_->{name} eq 'node_id' } @{ $shown->{fields} };
    my ($title) = grep { $_->{name} eq 'title' } @{ $shown->{fields} };
    $t->has($id,    { type => 'int', null => 'NO', key => 'PRI', default => undef, extra => 'auto_increment' }, 'its key column');
    $t->has($title, { type => 'char(240)', null => 'YES' }, 'and another');
    my ($primary) = grep { $_->{key_name} eq 'PRIMARY' } @{ $shown->{indexes} };
    $t->has($primary, { column_name => 'node_id', seq_in_index => 1 }, 'and its indexes');

    for my $name ('no_such_table', 'not a table; at all', 'nod_') {
        my $id = $DB->insertNode($name, 'dbtable', $t->id_of('admin'), {}, 'skip maintenance');
        $t->at_end(sub { $DB->sqlDelete('node', "node_id=$id") });
        $t->sends(admin => $id, 'display', { 'table.name' => $name, 'table.engine' => 'Unknown', fields => [], indexes => [] }, "'$name', which has no table: nothing to list");
    }
};

subtest 'stored data' => sub {
    $t->sends(admin => $node{datastash}, 'display', { 'datastash.title' => $t->title($node{datastash}), 'datastash.parsed_data' => [ { title => 'one' }, { title => 'two' } ],
        'datastash.vars_length' => 33, 'datastash.parse_error' => undef }, 'is shown as data');

    my %stash = (accents => '{"title":"Café"}', broken => '[{"title":', empty => '');
    my %id = map { $_ => $t->node("$_ stash", 'datastash', undef, { vars => $stash{$_} }) } keys %stash;
    $t->sends(admin => $id{accents}, 'display', { 'datastash.parsed_data.title' => 'Café', 'datastash.parse_error' => undef }, 'accents survive');
    $t->sends(admin => $id{empty}, 'display', { 'datastash.parsed_data' => undef, 'datastash.parse_error' => undef, 'datastash.vars_length' => 0 }, 'nothing stored yet is not an error');
    my $broken = $t->data(admin => $id{broken});
    $t->has($broken, { 'datastash.vars_raw' => $stash{broken}, 'datastash.parsed_data' => undef }, 'what cannot be read is shown as it is');
    ok($broken->{datastash}{parse_error}, 'with the reason');
};

subtest 'a container' => sub {
    my $shown = $t->data(developer => $node{container})->{container};
    is($shown->{title}, $t->title($node{container}), 'its name');
    like($shown->{context_preview}, qr/\Aline 1\nline 2\n.*\.\.\.\z/s, 'the start of what it holds');
    ok(length $shown->{context_preview} < 600, 'and only the start');

    my $inner = $t->node('inner container', 'container', $GONE, { context => 'short', parent_container => $node{container} });
    $t->sends(developer => $inner, 'display', { 'container.context_preview' => 'short', 'container.parent_container' => $node{container} }, 'a short one is shown whole, with its parent, though its maker is gone');
    $t->sends(developer => $t->node('bare container', 'container'), 'display', { 'container.context_preview' => '', 'container.parent_container' => 0 }, 'an empty one');
};

subtest 'a schema' => sub {
    $t->sends(developer => $node{schema}, 'display', { 'schema.title' => $t->title($node{schema}), 'schema.doctext' => '<schema/>', 'schema.author.title' => $t->title($maker),
        'schema.extends.title' => 'e2node' }, 'its text, its author and the type it describes');
    $t->sends(developer => $t->node('bare schema', 'schema', $GONE, { schema_extends => $GONE }), 'display',
        { 'schema.doctext' => '', 'schema.author.title' => 'Unknown', 'schema.extends' => undef }, 'one whose author and type are gone');
};

subtest 'an achievement' => sub {
    $t->sends(developer => $node{achievement}, 'display', { 'achievement.title' => $t->title($node{achievement}), 'achievement.display' => '<b>Well done</b>', 'achievement.achievement_type' => 'reputation',
        'achievement.subtype' => 'wu', 'achievement.achievement_still_available' => 1 }, 'what a member who earns it is shown');
    like($t->data(developer => $node{achievement})->{achievement}{rule}, qr/can't be earned/, 'nothing awards this one, and the page says so');
    my $real = $DB->getNode('reputation100', 'achievement');
    like($t->data(developer => $real->{node_id})->{achievement}{rule}, qr/\b100\b/, 'one that is awarded says for what') if $real;
    $t->sends(developer => $t->node('retired', 'achievement', undef, { achievement_still_available => 0 }), 'display', { 'achievement.achievement_still_available' => 0 }, 'one no longer given');
};

subtest 'a stylesheet' => sub {
    my %shown = ('stylesheet.title' => $t->title($node{stylesheet}), 'stylesheet.doctext' => "body {\n  color: red;\n}\n", 'stylesheet.css_lines' => 3, 'stylesheet.css_length' => 23, 'stylesheet.author.title' => $t->title($maker));
    $t->sends(guest => $node{stylesheet}, 'display', { %shown, 'stylesheet.is_supported' => 0 }, 'its text, its size and its author');
    $DB->setNodeParam($t->fresh($node{stylesheet}), 'supported_sheet', 1);
    $t->sends(guest => $node{stylesheet}, 'display', { %shown, 'stylesheet.is_supported' => 1 }, 'and whether it is one of the themes on offer');
    $t->sends(guest => $t->node('bare stylesheet', 'stylesheet', $GONE), 'display', { 'stylesheet.doctext' => '', 'stylesheet.css_lines' => 0, 'stylesheet.css_length' => 0, 'stylesheet.author' => undef }, 'an empty one, its author gone');
};

subtest 'a notification' => sub {
    $t->sends(guest => $node{notification}, 'display', { 'notification.title' => $t->title($node{notification}), 'notification.description' => 'Something happened', 'notification.hourLimit' => 12,
        'notification.invalid_check_preview' => 'return 0;' }, 'what it is for and how long it lasts');
    like($t->data(guest => $node{notification})->{notification}{code_preview}, qr/\Aline 1\n.*\(truncated\)\z/s, 'long code is cut short, and says so');
    $t->sends(guest => $t->node('bare notification', 'notification'), 'display', { 'notification.hourLimit' => 0, 'notification.code_preview' => undef, 'notification.invalid_check_preview' => undef }, 'one with no code');
};

subtest 'a nodegroup' => sub {
    $t->sends(guest => $node{nodegroup}, 'display', { 'nodegroup.member_count' => 0, 'nodegroup.group' => [] }, 'an empty one');
    my $e2node = $t->node('in the group', 'e2node', $maker);
    my $orphan = $t->node('by nobody', 'e2node', $GONE);
    $DB->insertIntoNodegroup($t->fresh($node{nodegroup}), -1, [ $e2node, $orphan, $maker ]);
    $DB->sqlInsert('nodegroup', { nodegroup_id => $node{nodegroup}, nodegroup_rank => 9, orderby => 9, node_id => $GONE });
    $t->fresh($node{nodegroup});
    my %shown = (
        'nodegroup.title'          => $t->title($node{nodegroup}),
        'nodegroup.group.0.title'  => $t->title($e2node),
        'nodegroup.group.0.type'   => 'e2node',
        'nodegroup.group.0.author' => { node_id => $maker, title => $t->title($maker) },
        'nodegroup.group.1.title'  => $t->title($orphan),
        'nodegroup.group.1.author' => '(not sent)',
        'nodegroup.group.2.title'  => $t->title($maker),
        'nodegroup.group.2.type'   => 'user',
    );
    $t->sends($_->[0], $node{nodegroup}, 'display', { %shown, 'nodegroup.member_count' => 3, can_edit => $_->[1] }, "$_->[0]: everything in it that still exists, of any type" . ($_->[1] ? ', and an edit button' : ''))
        for [ guest => 0 ], [ editor => 0 ], [ admin => 1 ];
};

subtest 'mail' => sub {
    my %shown = ('mail.title' => $t->title($node{mail}), 'mail.doctext' => 'Dear member', 'mail.from_address' => 'help@example.com', 'mail.recipient' => { node_id => $maker, title => $t->title($maker) });
    $t->sends($_->[0], $node{mail}, 'display', { %shown, can_edit => $_->[1] }, "$_->[0]: who it is from and to, and what it says") for [ member => 0 ], [ editor => 0 ], [ admin => 1 ];
    $t->sends(member => $t->node('bare mail', 'mail', $GONE), 'display', { 'mail.doctext' => '', 'mail.from_address' => '', 'mail.recipient' => undef }, 'to someone who is gone, with nothing in it');
};

subtest 'the source links lead to files that exist' => sub {
    my %page = (%node, stylesheet => $DB->getNode('jukka emulation', 'stylesheet')->{node_id});    # one that has a file
    for my $type (qw(container schema achievement notification stylesheet)) {
        my $map = $t->data(developer => $page{$type})->{sourceMap};
        my @paths = map { $_->{path} } @{ $map->{components} || [] };
        ok(@paths > 1, "$type: has links");
        is_deeply([ grep { !-e "$FindBin::Bin/../$_" } @paths ], [], 'all to real files');
    }
};

$t->nobody_visited;
done_testing();
