#!/usr/bin/perl -w
# Who adds someone to a usergroup, or removes them, is in the security log

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::SecurityLog qw(SECLOG_USERGROUP_MEMBERS);
use WriteTest;

my $t = WriteTest->new('memberlog') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my ($group, $one, $two) = ($t->node('tea', 'usergroup'), $t->member, $t->member);
my $link = '[' . $t->title($group) . '[usergroup]]';   # Security Monitor makes a link of it
$t->at_end(sub { $DB->sqlDelete('seclog', "seclog_event=" . SECLOG_USERGROUP_MEMBERS . " AND seclog_subject IN ($one, $two, $group)") });

# What was logged since the last time it was asked: [who, whom, what]
my $seen = 0;
my $logged = sub {
    my $rows = $DB->{dbh}->selectall_arrayref(
        'SELECT seclog_id, seclog_user, seclog_subject, seclog_details FROM seclog
          WHERE seclog_event=? AND seclog_subject IN (?, ?, ?) AND seclog_id > ? ORDER BY seclog_id', undef,
        SECLOG_USERGROUP_MEMBERS, $one, $two, $group, $seen);
    $seen = $rows->[-1][0] if @$rows;
    return [ map { [ @$_[1 .. 3] ] } @$rows ];
};
my $do = sub { my ($who, $what, @ids) = @_; return $t->post($who, "/api/usergroups/$group/action/$what", \@ids) };
my $editor = $t->editor;

ok($do->($editor, 'adduser', $one, $two)->{group}, 'an editor adds two people');
is_deeply($logged->(), [ [ $editor, $one, "added to $link" ], [ $editor, $two, "added to $link" ] ], 'an entry for each');

$do->($editor, 'adduser', $one);
is_deeply($logged->(), [], 'someone who is in it already is not added');

$do->($one, 'adduser', $one);
is_deeply($logged->(), [], 'nor does a member who may not add anyone');

ok($do->($editor, 'removeuser', $one, $group)->{group}, 'an editor removes one, and one who is not in it');
is_deeply($logged->(), [ [ $editor, $one, "removed from $link" ] ], 'one entry');

ok($t->post($two, "/api/usergroups/$group/action/leave", {})->{success}, 'the other leaves');
is_deeply($logged->(), [], 'which is not logged');

my $page = $t->get($editor, '/api/security_monitor?sectype=' . SECLOG_USERGROUP_MEMBERS);
my ($entry) = grep { $_->{subject_id} == $one && $_->{details} =~ /^added/ } @{ $page->{entries} };
is($entry && $entry->{subject_title}, $t->title($one), 'Security Monitor shows who was added');

done_testing();
