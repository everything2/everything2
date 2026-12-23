#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 325_display_text_pages.t
#
# Pages send their type and their data; titles, instructions and refusals are
# written in React (#4781). One row per page: exactly which keys it sends, to
# whom. A page that starts sending a "message" again shows up here.
#
# Every page is built with a request that dies if its parameters are read.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::PureGates;
use TestRoute;
use TestSeed;

{
    package NoParams;
    sub new     { my ($class, %args) = @_; return bless {%args}, $class; }
    sub user    { return $_[0]->{user}; }
    sub node    { return $_[0]->{node}; }
    sub VARS    { return $_[0]->{user}->VARS; }
    sub get_ip  { return '127.0.0.1'; }
    sub param   { die "read the parameter '$_[1]'\n"; }
    sub cgi     { die "read the query\n"; }
}

initEverything('development-docker');
END { TestSeed::cleanup($DB) if $DB }

my %who = (
    guest  => $Everything::CONF->guest_user,
    member => TestSeed::make_user($DB, $APP, label => 'dt', password => 'blah')->{node_id},
    editor => $DB->getNode('genericeditor', 'user')->{node_id},
    admin  => $DB->getNode('root', 'user')->{node_id},
);

# What the page sends this reader
sub page {
    my ($page, $role) = @_;
    my $class = "Everything::Page::$page";
    (my $file = "$class.pm") =~ s{::}{/}g;
    require $file;
    return $class->new->buildReactData(NoParams->new(user => $APP->node_by_id($who{$role}), node => $APP->node_by_id($who{admin})));
}
sub keys_of { my ($data) = @_; return join ' ', sort grep { $_ ne 'type' } keys %$data; }

# --- pages that are nothing but their type -------------------------------------------
my $route = TestRoute->new($DB);
SKIP: {
    skip 'app.psgi unavailable', 4 unless $route;
    for my $row (
        ['mark all discussions as read', 'oppressor_superdoc',  'mark_all_discussions_as_read'],
        ["nate's secret unborg doc",     'restricted_superdoc', 'nate_s_secret_unborg_doc'],
        ['The Tokenator',                'restricted_superdoc', 'the_tokenator'],
        ['E2 Full Text Search',          'superdoc',            'full_text_search'],
    ) {
        my ($title, $nodetype, $type) = @$row;
        my $node = $DB->getNode($title, $nodetype);
        is_deeply($route->page($who{admin}, $node->{node_id}), { type => $type }, "$title sends its type");
    }
}
is_deeply(page('everything_poll_creator', 'member'), { type => 'everything_poll_creator' }, 'everything_poll_creator sends its type');

# --- pages with data: these keys and no others ---------------------------------------
for my $row (
    ['available_rooms',              'guest',  'rooms'],
    ['bad_spellings_listing',        'guest',  'setting_node_id shown_count spellings total_count user_has_disabled'],
    ['cache_dump',                   'admin',  'cache_size group_cache group_cache_size max_size memoize_cache nodes num_permanent perf_stats process_id stash_cache type_stats'],
    ['drafts_for_review',            'editor', 'drafts'],
    ['e2_gift_shop',                 'member', 'giftShop'],
    ['e2_penny_jar',                 'member', 'pennies_in_jar'],
    ['everything_finger',            'member', 'total users'],
    ['gp_optouts',                   'admin',  'users'],
    ['ip_blacklist',                 'admin',  'entries guest_user_id offset page_size source total_count'],
    ['mass_ip_blacklister',          'admin',  'entries guest_user_id offset page_size source total_count'],
    ['iron_noder_progress',          'member', 'is_historical is_iron_leader is_participant max_daylogs participants stats writeup_goal year'],
    ['my_recent_writeups',           'member', 'writeup_count'],
    ['nodetype_changer',             'admin',  'node_id nodetypes'],
    ['sql_prompt',                   'admin',  'formatStyle node_id'],
    ['super_mailbox',                'admin',  'bots'],
    ['theme_nirvana',                'guest',  'current_style has_custom_style stylesheets'],
    ['usergroup_attendance_monitor', 'admin',  'count inactive_users'],
    ['users_with_infravision',       'admin',  'count users'],
) {
    my ($page, $role, $keys) = @$row;
    my $data = page($page, $role);
    is(keys_of($data), $keys, "$page sends its data to $role");
}
ok(!exists page('guest_front_page', 'guest')->{hero}, "guest_front_page doesn't send the welcome text");
{
    # A member with no sidebar saved yet opens the signed-out front page
    require Everything::Page::guest_front_page;
    my $user = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'dtside', password => 'blah')->{node_id});
    delete $user->VARS->{nodelets};
    Everything::Page::guest_front_page->new->buildReactData(NoParams->new(user => $user, node => $user));
    ok(!$user->VARS->{nodelets}, "guest_front_page doesn't give a member the signed-out sidebar");
}

# --- when a page has something to say, it's a code -------------------------------------
sub says {
    my ($page, $role, $state) = @_;
    is_deeply(page($page, $role), { type => $page, %$state }, "$page: " . join(', ', map { "$_ $state->{$_}" } sort keys %$state));
    return;
}
says($_, 'editor', { state => 'admin_only' })
    for qw(cache_dump nodetype_changer usergroup_attendance_monitor usergroup_message_archive_manager);
is_deeply(page($_, 'editor'), { type => $_, source => $_, state => 'admin_only' }, "$_: state admin_only")
    for qw(ip_blacklist mass_ip_blacklister);
says('sql_prompt',         'editor', { state => 'unauthorized' });
says('super_mailbox',      'member', { state => 'no_mailboxes' });
says('create_category',    'member', { state => 'needs_level' });
says('blind_voting_booth', 'member', { state => 'no_votes_left' });
says('go_outside',         'member', { success => 1 });
{
    my $user = $DB->getNodeById($who{member}, 'force');
    my $vars = $APP->getVars($user);
    $vars->{lockedin} = time + 600;
    Everything::setVars($user, $vars);
    $DB->updateNode($user, -1);
    is_deeply(page('go_outside', 'member'), { type => 'go_outside', success => 0, locked_in => 1, remaining_time => 10 },
        'go_outside: locked in, and for how long');
}

# ...including what only a broken database brings out: hide what the page depends on
sub page_without {
    my ($hidden, @page) = @_;
    no warnings 'redefine';
    my $getNode = \&Everything::NodeBase::getNode;
    local *Everything::NodeBase::getNode = sub { return if $hidden->(@_[1, 2]); goto &$getNode; };
    return page(@page);
}
for my $row (
    ['available_rooms',       'guest',  'room',                'no_room_type'],
    ['bad_spellings_listing', 'guest',  'bad spellings en-US', 'no_setting'],
    ['drafts_for_review',     'editor', 'review',              'no_review_status'],
    ['super_mailbox',         'editor', 'bot inboxes',         'no_setting'],
) {
    my ($page, $role, $title, $state) = @$row;
    is_deeply(page_without(sub { ($_[0] // '') eq $title }, $page, $role), { type => $page, state => $state }, "$page without '$title': $state");
}
is_deeply(page_without(sub { ($_[1] // '') eq 'e2node' }, 'everything_i_ching', 'guest'), { type => 'everything_i_ching', state => 'no_writeups' },
    'everything_i_ching without its hexagrams: no_writeups');
{
    my $data = page_without(sub { ($_[0] // '') eq 'ironnoders' }, 'iron_noder_progress', 'member');
    is(keys_of($data), 'is_historical state year', 'iron_noder_progress without its usergroup');
    is($data->{state}, 'no_group', '  says no_group');
}

# --- the flags and counts that used to arrive as symbols -------------------------------
{
    my @flags = map { @{ $_->{flags} } } @{ page('everything_finger', 'editor')->{users} };
    is(scalar(grep { exists $_->{label} } @flags), 0, "everything_finger names the flags, it doesn't draw them");
    my ($default) = @{ page('theme_nirvana', 'guest')->{stylesheets} };
    ok($default->{is_default} && !exists $default->{user_count}, 'theme_nirvana marks the default stylesheet');
}

# --- the username form answers in codes ------------------------------------------------
{
    require Everything::Page::your_nodeshells;
    my $form = Everything::Page::your_nodeshells->new;
    my $ask = sub { my ($name) = @_; no warnings qw(redefine once); local *NoParams::param = sub { return $name }; return $form->validate_username(NoParams->new); };
    is_deeply($ask->(undef), { result => undef, error => undef, message => 'no_username' }, 'no name given');
    is_deeply($ask->('nobody by this name'), { result => undef, error => 'no_such_user', message => undef }, 'a name that is nobody');
    is($ask->('root')->{result}->title, 'root', 'a name that is somebody');
}

done_testing();
