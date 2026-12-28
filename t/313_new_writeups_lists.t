#!/usr/bin/perl -w
# What the New Writeups and New Logs nodelets list, from a list of recent writeups made up here.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::NodeBase;
use TestSeed;
use TestRoute;

initEverything 'everything';
my $route  = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $APP    = $Everything::APP;
my $member = TestSeed::make_user($DB, $APP, label => 'nwl-m', password => 'blah');
my $editor = $DB->getNode('genericeditor', 'user');
my $hated  = 987654;

my @recent;
my $real_stash = \&Everything::NodeBase::stashData;
{
    no warnings 'redefine';
    *Everything::NodeBase::stashData = sub {
        my ($this, $name, @rest) = @_;
        return $real_stash->(@_) unless $name eq 'newwriteups' && !@rest;
        return [map { { %$_ } } @recent];
    };
}
my $id = 900_000_000;
sub wu {
    my ($title, %is) = @_;
    return { node_id => ++$id, title => $title, author => { node_id => $is{by} || 1, title => 'someone' },
        notnew => $is{hidden} || 0, is_junk => $is{junk} || 0, is_log => $is{log} || 0 };
}
sub user { my ($row) = @_; return $APP->get_blessed_node($row); }
sub titles { my ($list) = @_; return [map { $_->{title} } @$list]; }

subtest 'New Writeups fills up to its limit (#4185)' => sub {
    @recent = ((map { wu("hidden $_", hidden => 1) } 1 .. 30), (map { wu("shown $_") } 1 .. 50));
    my $list = user($member)->new_writeups;
    is(scalar @$list, 40, 'forty, past thirty hidden ones');
    is($list->[0]{title}, 'shown 1', '... the most recent first');
    is(scalar @{ user($member)->new_writeups(5) }, 5, 'a smaller limit holds');
    is(user($editor)->new_writeups->[0]{title}, 'hidden 1', 'an editor sees the hidden ones');
};

subtest 'New Logs shows logs that are hidden from New Writeups (#3350)' => sub {
    @recent = (wu('a thing'), wu('hidden log', log => 1, hidden => 1), wu('plain log', log => 1),
        wu('junk log', log => 1, junk => 1), wu('hated log', log => 1, by => $hated), wu('hidden thing', hidden => 1));
    my $vars = $APP->getVars($member);
    $vars->{unfavoriteusers} = "$hated";
    Everything::setVars($member, $vars);

    is_deeply(titles(user($member)->new_logs), ['hidden log', 'plain log'], 'a member');
    is_deeply(titles(user($editor)->new_logs), ['hidden log', 'plain log', 'junk log', 'hated log'], 'an editor');
    is_deeply(titles(user($member)->new_writeups), ['a thing', 'plain log'], 'New Writeups still leaves the hidden one out');

    @recent = map { wu("log $_", log => 1) } 1 .. 30;
    is(scalar @{ user($member)->new_logs }, 20, 'twenty of them');

    @recent = (wu('hidden log', log => 1, hidden => 1));
    my $r = $route->get($member, '/api/newwriteups/logs');
    is($route->status, 200, 'the refresh endpoint');
    is_deeply(titles($r), ['hidden log'], '... has the same list') if ref $r eq 'ARRAY';
    ok(ref $r eq 'ARRAY', '... as a list');
};

subtest 'what each writeup says' => sub {
    @recent = (wu('a thing'), wu('hidden log', log => 1, hidden => 1));
    my $guest = $route->get(undef, '/api/newwriteups');
    is($route->status, 200, 'a guest gets a list');
    is_deeply([sort keys %{$guest->[0]}], [qw(author is_junk is_log node_id notnew title)], '... which says nothing of votes');
    ok(exists $route->get($member, '/api/newwriteups')->[0]{hasvoted}, 'a member hears whether they voted');

    my $list = $route->get($editor, '/api/newwriteups');
    is_deeply([map { $list->[1]{$_} ? 'true' : 'false' } qw(is_log notnew is_junk)], [qw(true true false)], 'the marks an editor sees');
    ok(!(grep { !JSON::is_bool($_) } map { @$_{qw(is_log notnew is_junk hasvoted)} } @$list), '... are true or false, not numbers');

    @recent = ();
    is_deeply([map { $route->get($_, '/api/newwriteups') } undef, $member, $editor], [ [], [], [] ], 'with nothing new it is an empty list');
};

subtest 'on the page' => sub {
    @recent = (wu('hidden log', log => 1, hidden => 1));
    my $node = $DB->getNode('root', 'user');
    my $vars = $APP->getVars($member);

    $vars->{nodelets} = '1923735';
    my $e2 = $APP->buildNodeInfoStructure($node, $DB->getNodeById($member->{node_id}), $vars, Everything::Request->new);
    is_deeply(titles($e2->{newLogs}), ['hidden log'], 'a member with the nodelet gets the list');

    $vars->{nodelets} = '262';
    $e2 = $APP->buildNodeInfoStructure($node, $DB->getNodeById($member->{node_id}), $vars, Everything::Request->new);
    ok(!exists $e2->{newLogs}, '... and one without it does not');
};

{ no warnings 'redefine'; *Everything::NodeBase::stashData = $real_stash; }
TestSeed::cleanup($DB);
done_testing();
