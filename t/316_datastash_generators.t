#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 316_datastash_generators.t
#
# Every datastash generator the cron sidecar runs builds something the pages can
# read back (#4953). A generator that dies leaves its list frozen, quietly.
#
# What each one builds is caught on its way to the database, not saved: other
# tests and the dev site read the real stashes.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use JSON;
use Everything;
use Everything::Application;

initEverything('development-docker');

my %made;
END {
    for my $id (values %made) {
        $DB->nukeNode($DB->getNodeById($id, 'force'), -1, 1);
        $DB->sqlDelete('tomb', "node_id=$id");
    }
}

my $built;
{
    no warnings 'redefine';
    my $original = \&Everything::NodeBase::stashData;
    *Everything::NodeBase::stashData = sub {
        my ($this, $name, $data) = @_;
        return $original->($this, $name) unless defined $data;
        $built->{$name} = $data;
        return $data;
    };
}

my $generators = $APP->plugin_table('DataStash');
cmp_ok(scalar(keys %$generators), '>', 15, 'the generators are found');

# What the pages read from each: a list, unless named here
my %shape = (guestchrome => 'HASH', neglecteddrafts => 'HASH');

for my $name (sort keys %$generators) {
    subtest $name => sub {
        my $stash = $generators->{$name};
        $stash = $stash->new unless ref $stash;
        ok($DB->getNode($name, 'datastash'), 'has a node to be saved in');
        cmp_ok($stash->interval, '>', 0, 'is made again after a while');

        $built = {};
        my $ok = eval { $stash->generate; 1 };
        ok($ok, 'runs') or diag($@);
        is_deeply([ keys %$built ], [$name], 'saves its own stash and no other');
        my $data = $built->{$name};
        is(ref $data, $shape{$name} // 'ARRAY', 'in the form its readers expect');

        # A circular or blessed value would die here, or come back different
        my $json = eval { JSON->new->canonical->encode($data) };
        ok(defined $json, 'can be saved') or diag($@);
        is(eval { JSON->new->canonical->encode(JSON->new->decode($json)) }, $json, '... and read back the same');
    };
}

subtest 'e2nodes that share a title' => sub {
    my $root = $DB->getNode('root', 'user');
    my $type = $DB->getType('e2node');
    my $name = "T316 shared title $$";
    %made = map { $_ => $DB->insertNode("$name $_", $type, $root, {}, 1) } qw(first case same accent alone);
    my %title = (first => "$name \x{e9}a", case => uc "$name \x{e9}a", same => "$name \x{e9}a", accent => "$name ea", alone => "$name b");
    utf8::upgrade($_) for values %title;    # as text read from a request is
    # insertNode won't make a duplicate, so give them their titles afterwards
    $DB->sqlUpdate('node', { title => $title{$_} }, "node_id=$made{$_}") for keys %made;

    $built = {};
    $generators->{editing_e2nodes_with_duplicate_titles}->new->generate;
    my %listed = map { $_ => 1 } @{ $built->{editing_e2nodes_with_duplicate_titles} };
    ok($listed{ $made{$_} }, "$_: listed") for qw(first case same);
    ok(!$listed{ $made{$_} }, "$_: not listed") for qw(accent alone);
};

done_testing();
