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
    skip 'app.psgi unavailable', 5 unless $route;
    for my $row (
        ['mark all discussions as read', 'oppressor_superdoc',  'mark_all_discussions_as_read'],
        ["nate's secret unborg doc",     'restricted_superdoc', 'nate_s_secret_unborg_doc'],
        ['The Tokenator',                'restricted_superdoc', 'the_tokenator'],
        ['E2 Full Text Search',          'superdoc',            'full_text_search'],
        ['Everything Poll Creator',      'superdoc',            'everything_poll_creator'],
    ) {
        my ($title, $nodetype, $type) = @$row;
        my $node = $DB->getNode($title, $nodetype);
        is_deeply($route->page($who{admin}, $node->{node_id}), { type => $type }, "$title sends its type");
    }
}

# --- pages with data: these keys and no others ---------------------------------------
for my $row (
    ['e2_gift_shop',                 'member', 'giftShop'],
    ['sql_prompt',                   'admin',  'formatStyle node_id'],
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
says('sql_prompt',         'editor', { state => 'unauthorized' });
says('create_category',    'member', { state => 'needs_level' });
says('blind_voting_booth', 'member', { state => 'no_votes_left' });

# --- the username form answers in codes ------------------------------------------------
{
    require Everything::API::nodeshells;
    my $form = Everything::API::nodeshells->new;
    my $ask = sub { my ($name) = @_; no warnings qw(redefine once); local *NoParams::param = sub { return $name }; return $form->validate_username(NoParams->new); };
    is_deeply($ask->(undef), { result => undef, error => undef, message => 'no_username' }, 'no name given');
    is_deeply($ask->('nobody by this name'), { result => undef, error => 'no_such_user', message => undef }, 'a name that is nobody');
    is($ask->('root')->{result}->title, 'root', 'a name that is somebody');
}

done_testing();
