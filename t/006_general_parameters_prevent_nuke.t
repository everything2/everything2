#!/usr/bin/perl -w

use strict;
use warnings;

#############################################################################
# 006_general_parameters_prevent_nuke.t
#
# A node's parameters (#5088): which ones each type can have and what values
# they take (Everything::Parameters), and reading, setting and removing them
# on the node object.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Parameters;
use Everything::SecurityLog qw(SECLOG_PARAMETER_CHANGE);
use TestSeed;

initEverything 'everything';
plan skip_all => 'Not in the development environment' unless $Everything::CONF->is_development;

my $user  = $APP->node_by_id(TestSeed::make_user($DB, $APP, label => 'params')->{node_id});
my $name  = $user->title;
END { TestSeed::cleanup($DB) if $DB }
my $root  = $APP->node_by_name('root', 'user');
my $group = $APP->node_by_name('News', 'usergroup') || $APP->node_by_name('gods', 'usergroup');
my $logged = sub { return $DB->sqlSelectHashref('*', 'seclog', 'seclog_event=' . SECLOG_PARAMETER_CHANGE, 'ORDER BY seclog_id DESC LIMIT 1') || {} };

subtest 'which parameters a type can have' => sub {
    my ($for_user, $for_group, $for_other) = map { Everything::Parameters->for_type($_) } qw(user usergroup document);
    ok($for_user->{cancloak}, 'a user can be let cloak');
    ok($for_user->{prevent_nuke}, '  and be protected, like any node');
    ok(!$for_user->{usergroup_owner}, '  and has no owner');
    ok($for_group->{usergroup_owner}, 'a usergroup has one');
    ok(!$for_group->{cancloak}, '  and does not cloak');
    is_deeply([ sort keys %$for_other ], [ sort 'prevent_nuke', map { ("disable_$_", "override_disable_$_") } qw(bookmark cool weblog category) ],
        'a document: the ones for any node');
};

subtest 'which values they take' => sub {
    my @cases = (
        [ prevent_nuke    => [ 1, '1' ], [ 0, 2, 'yes', '', undef ] ],
        [ level_override  => [ 0, 30, '-1' ], [ '3.5', 'ten', '', "3\n" ] ],
        [ book_isbn       => [ '0123456789', '978-0123456789' ], [ '012345678', '978-012345678X' ] ],
        [ book_author     => [ 'Anyone at all' ], [ undef ] ],
        [ no_such_thing   => [], [ 1 ] ],
    );
    for my $case (@cases) {
        my ($name, $good, $bad) = @$case;
        ok(Everything::Parameters->takes($name, $_),  "$name can be $_") for @$good;
        ok(!Everything::Parameters->takes($name, $_), "$name can't be " . ($_ // 'nothing')) for @$bad;
    }
};

subtest 'setting one and taking it off' => sub {
    is($user->parameter('prevent_nuke'), undef, 'not set to begin with');
    is($user->set_parameter('prevent_nuke', 1, $root), 1, 'set');
    is($user->parameter('prevent_nuke'), 1, '  and read');
    is($APP->node_by_id($user->node_id)->parameter('prevent_nuke'), 1, '  by anyone');

    my $log = $logged->();
    is($log->{seclog_user}, $root->node_id, 'the security log says who did it');
    is($log->{seclog_details}, "Set parameter 'prevent_nuke' as '1' on '$name'", '  and what');

    is($user->set_parameter('prevent_nuke', 'maybe', $root), 0, "it won't take a value that makes no sense");
    is($user->set_parameter('usergroup_owner', $root->node_id, $root), 0, "  nor one that isn't for users");
    is($user->parameter('prevent_nuke'), 1, '  and stays as it was');
    is($user->parameter('usergroup_owner'), undef);

    is($user->remove_parameter('prevent_nuke', $root), 1, 'taken off');
    is($user->parameter('prevent_nuke'), undef, '  and gone');
    is($logged->()->{seclog_details}, "Deleted parameter 'prevent_nuke' from '$name'", '  which is logged as well');
    is($user->remove_parameter('cancloak'), 1, 'taking off one that is not set is fine');
    is($user->remove_parameter('usergroup_owner'), 0, "  unless a user can't have it");
};

subtest "a usergroup's own" => sub {
    my $before = { map { $_ => $group->parameter($_) } qw(usergroup_owner allow_message_archive) };
    $group->remove_parameter($_) for keys %$before;
    is($group->owner_id, 0, 'nobody owns it');
    is($group->is_owned_by($user), 0, "  so this user doesn't");
    is($group->keeps_messages, 0, 'and it keeps no messages');
    $group->set_parameter('usergroup_owner', $user->node_id);
    $group->set_parameter('allow_message_archive', 1);
    is($group->owner_id, $user->node_id, 'now somebody does');
    is($group->is_owned_by($user), 1, '  this user');
    is($group->is_owned_by($root), 0, '  not an admin');
    is($group->keeps_messages, 1, 'and it keeps them');
    defined $before->{$_} ? $group->set_parameter($_, $before->{$_}) : $group->remove_parameter($_) for keys %$before;
};

done_testing();
