#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# A member's writeups as the search page, the two XML tickers and the speedometer list them:
# order, C!s, votes, and what's shown to the writer and to everyone else.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestRoute;
use TestSeed;

initEverything 'everything';

my $DB  = $Everything::DB;
my $APP = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB; }

my $route  = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $writer = TestSeed::make_user($DB, $APP, label => 'writer', password => 'pass-word');
my $reader = TestSeed::make_user($DB, $APP, label => 'reader', password => 'pass-word');
my $tag    = "wulist$$" . time();
my $idea   = $DB->getNode('idea', 'writeuptype')->{node_id};

# Oldest first; reputation runs the other way to the dates
my (@made, @wu);
for my $n (1 .. 3) {
    my $parent = $DB->insertNode("$tag $n", $DB->getType('e2node'), $writer, {});
    my $id     = $DB->insertNode("$tag $n (idea)", $DB->getType('writeup'), $writer,
        { parent_e2node => $parent, wrtype_writeuptype => $idea, doctext => 'words' }, 1);
    push @made, $id, $parent;
    push @wu, $id;
    $DB->sqlUpdate('writeup', { publishtime => "2020-01-0$n 00:00:00", parent_e2node => $parent, wrtype_writeuptype => $idea,
        cooled => $n == 2 ? 1 : 0 }, "writeup_id=$id");
    $DB->sqlUpdate('node', { reputation => 4 - $n }, "node_id=$id");
    $DB->getNodeById($id, 'force');
}
$DB->sqlInsert('coolwriteups', { coolwriteups_id => $wu[1], cooledby_user => $reader->{node_id} });
$DB->sqlInsert('vote', { vote_id => $wu[2], voter_user => $reader->{node_id}, weight => 1 });

my $listed = sub {
    my ($user, $order) = @_;
    my $r = $route->get($user, "/api/user_search?username=$writer->{title}&orderby=$order");
    return $r;
};
my $ids = sub { return [map { $_->{node_id} } @{ $_[0]->{writeups} || [] }] };
is_deeply($ids->($listed->($writer, 'reputation_desc')), [@wu], 'the writer sorts by reputation');
is_deeply($ids->($listed->($reader, 'reputation_desc')), [reverse @wu], 'anyone else gets the newest first');
is_deeply($ids->($listed->($reader, 'publishtime_asc')), [@wu], '...or the oldest');

my $xml = sub {
    my ($user, $title, $args) = @_;
    my $id = $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title));
    $route->get($user, "/?node_id=$id&$args");
    return $route->content;
};
my $one = $xml->($reader, 'User Search XML Ticker', "usersearch=$writer->{title}");
is_deeply([$one =~ /(\Q$tag\E \d) \(idea\)/g], ["$tag 3", "$tag 2", "$tag 1"], 'the first ticker lists them, newest first')
    or diag $one;
like($one, qr/\Q$reader->{title}\E/, '...with who cooled one');

for my $user ($writer, $reader, undef) {
    my $who = $user ? $user == $writer ? 'the writer' : 'a member' : 'a guest';
    my $two = $xml->($user, 'User Search XML Ticker II', "searchuser=$writer->{title}&sort=publication");
    my %seen;
    my @order = grep { !$seen{$_}++ } $two =~ /(\Q$tag\E \d) \(idea\)/g;
    is(scalar(@order), 3, "the second ticker lists all three for $who") or diag $two;
    is($two =~ /<rep\b/ ? 1 : 0, $user && $user == $writer ? 1 : 0, "...reputation only for the writer ($who)");
    like($two, qr/cools=["']1["']/, '...with the C!s');
    like($two, qr/wrtype=["']idea["']/, '...and the type');
}

my $all = $xml->(undef, 'User Search XML Ticker II', "searchuser=$writer->{title}&nolimit=1&count=1");
my %listed = map { $_ => 1 } $all =~ /(\Q$tag\E \d) \(idea\)/g;
is(scalar(keys %listed), 3, 'a guest who asks for no limit gets the longest page');

my $speed = $route->get($reader, "/api/noding_speedometer?speedyuser=$writer->{title}&clocknodes=3");
diag explain $speed unless is($route->status, 200, 'the speedometer runs');

# The writeup and its e2node as XML
$route->get($reader, "/?node_id=$wu[2]&displaytype=xml");
like($route->content, qr/\Q$tag\E 3/, 'a writeup as XML');
unlike($route->content, qr/<(?:reputation|totalvotes)\b/, '...leaves the voting out for readers');

$DB->sqlDelete('coolwriteups', "coolwriteups_id=$wu[1]");
$DB->sqlDelete('vote', "vote_id=$wu[2]");
for my $id (@made) {
    my $node = $DB->getNodeById($id, 'force') or next;
    $DB->nukeNode($node, -1, 0, 1);
    $DB->sqlDelete('tomb', 'node_id=' . int($id));
}

done_testing();
