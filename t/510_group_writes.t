#!/usr/bin/perl -w
#
# Writing a group's members is all or nothing, and tries again after a deadlock (#5091).
#
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib '/var/libraries/lib/perl5';

use Test::More;
use Everything;

initEverything 'everything';
my $DB = $Everything::DB;
local $SIG{__WARN__} = sub { };    # what it logs about the ones that fail

my @made;
END { for my $id (reverse @made) { my $node = $DB->getNodeById($id, 'force') or next; $DB->nukeNode($node, -1, 1) } }

sub add {
    my ($label) = @_;
    my $id = $DB->insertNode("group writes $label $$ " . time, 'e2node', -1, {}, 1) or die "not made: $label";
    push @made, $id;
    return $id;
}
sub members { my ($group) = @_; return $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id=? ORDER BY orderby', undef, $group) }

# The database refuses these writes to a group, counted from 1, as it does the one it picks in a deadlock
sub refusing {
    my ($which, $do) = @_;
    my ($real, $writes) = (\&Everything::NodeBase::sqlInsert, 0);
    no warnings 'redefine';
    local *Everything::NodeBase::sqlInsert = sub {
        my ($this, $table, @rest) = @_;
        return $this->{dbh}->do(q{SIGNAL SQLSTATE '40001' SET MYSQL_ERRNO = 1213, MESSAGE_TEXT = 'Deadlock found'})
            if $table eq 'nodegroup' && $which->(++$writes);
        return $real->($this, $table, @rest);
    };
    return $do->();
}

my ($group, @member) = map { add($_) } qw(group one two three);
$DB->insertIntoNodegroup($DB->getNodeById($group), -1, [ @member ]);
is_deeply(members($group), [@member], 'a group of three');

for my $raise (0, 1) {    # it's on, unless E2_STOP_ON_QUERY_ERROR is 0
    local $DB->{dbh}->{RaiseError} = $raise;
    local $DB->{dbh}->{PrintError} = 0;
    subtest "errors are @{[ $raise ? 'raised' : 'returned' ]}" => sub {
        my $row = $DB->getNodeById($group);
        my $now = [@member];
        my $new = [ reverse @member ];
        is(refusing(sub { $_[0] >= 2 }, sub { $DB->replaceNodegroup($row, [@$new], -1) }), undef, 'a change that is never let through says so');
        is_deeply(members($group), $now, '... and leaves the group as it was');
        is_deeply($DB->getNodeById($group)->{group}, $now, '... for whoever loads it too');
        is_deeply($row->{group}, $now, '... and for whoever asked');

        ok(refusing(sub { $_[0] == 2 }, sub { $DB->replaceNodegroup($row, [@$new], -1) }), 'one refused once goes through');
        is_deeply(members($group), $new, '... as a whole');
        is_deeply($row->{group}, $new, '... and the caller has the new members');
        ok($DB->{dbh}->{AutoCommit}, '... with no transaction left open');

        my $added = add("added $raise");
        ok(refusing(sub { $_[0] == 1 }, sub { $DB->insertIntoNodegroup($row, -1, $added) }), 'one more, refused once');
        is_deeply(members($group), [ @$new, $added ], '... is added');

        ok(!$DB->transactionWrap(sub { $DB->replaceNodegroup($DB->getNodeById($group), [@$now], -1); die "no\n" }, 1), "a transaction that fails");
        is_deeply(members($group), [ @$new, $added ], '... takes the change in it back');
        ok($DB->replaceNodegroup($row, [@$now], -1), 'and back');
        is_deeply(members($group), $now, '... to how it began');
    };
}

done_testing();
