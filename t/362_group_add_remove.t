#!/usr/bin/perl -w
#
# group_add and group_remove on a group node (#4315): many changes in a row are all seen, by this
# worker and by another; nothing is added twice; and a change made to the group meanwhile on
# another worker is kept. "Another worker" is a second NodeBase with its own cache.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use TestSeed;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;

my @planted;
END {
    for my $id (@planted) {
        $DB->sqlDelete('nodegroup', "nodegroup_id=$id");
        if (my $n = $DB->getNodeById($id, 'force')) { $DB->nukeNode($n, -1, 1) }
        $DB->sqlDelete('tomb', "node_id=$id");
    }
    TestSeed::cleanup($DB);
}

my $root    = $APP->node_by_name('root', 'user');
my @members = map { TestSeed::make_user($DB, $APP, label => "grp$_")->{node_id} } 1 .. 6;
my $other   = Everything::NodeBase->new;

sub new_group {
    my ($label) = @_;
    my $id = $DB->insertNode("Group add $label $$", 'usergroup', $root->NODEDATA, { doctext => 'before' }, 'skip maintenance');
    push @planted, $id;
    return $id;
}
sub stored { return $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id=? ORDER BY orderby', {}, $_[0]) }
sub other_next_request { $other->{cache}->resetCache; return $other->getNodeById($_[0]) }

subtest 'adding and removing, over and over' => sub {
    my $id = new_group('many');
    my @want;
    for my $round (1 .. 5) {
        $DB->{cache}->resetCache;
        my $group = $APP->node_by_id($id);
        other_next_request($id);

        is($group->group_add([@members], $root), $group, "round $round: all added, in one call");
        is_deeply(stored($id), \@members, 'stored');
        is_deeply($group->NODEDATA->{group}, \@members, 'this copy has them');
        is_deeply([ map { $_->node_id } @{ $group->group } ], \@members, 'as nodes too');
        is_deeply($DB->getNodeById($id)->{group}, \@members, "this worker's cached copy has them");
        is_deeply(other_next_request($id)->{group}, \@members, 'and the other worker');

        my ($first, @rest) = @members;
        $group->group_remove([@rest], $root);
        is_deeply(stored($id), [$first], 'all but one removed');
        is_deeply($group->NODEDATA->{group}, [$first], 'this copy has the one');
        is_deeply([ map { $_->node_id } @{ $group->group } ], [$first], 'as a node too');
        is_deeply($DB->getNodeById($id)->{group}, [$first], "this worker's cached copy too");
        is_deeply(other_next_request($id)->{group}, [$first], 'and the other worker');
        $group->group_remove([$first], $root);
    }
};

subtest 'nothing is added twice' => sub {
    my $id = new_group('twice');
    my $group = $APP->node_by_id($id);
    $group->group_add([ @members[0, 1, 0] ], $root);
    is_deeply(stored($id), [ @members[0, 1] ], 'in one call');
    $group->group_add([ $members[1] ], $root);
    is_deeply(stored($id), [ @members[0, 1] ], 'or in two');
};

subtest "another worker's change to the group is kept" => sub {
    for my $change (qw(group_add group_remove)) {
        my $id = new_group($change);
        $DB->insertIntoNodegroup($DB->getNodeById($id), -1, $members[0]);
        my $group = $APP->node_by_id($id);

        my $copy = other_next_request($id);
        $copy->{doctext} = 'changed meanwhile';
        ok($other->updateNode($copy, -1, undef, 'skip maintenance'), "$change: another worker saves a new description");

        $group->$change([ $change eq 'group_add' ? $members[1] : $members[0] ], $root);
        is($DB->sqlSelect('doctext', 'document', "document_id=$id"), 'changed meanwhile', 'it is still there');
        is($group->NODEDATA->{doctext}, 'changed meanwhile', 'and this copy has it');
    }
};

done_testing();
