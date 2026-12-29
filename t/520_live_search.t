#!/usr/bin/perl -w
# The search box's suggestions (/api/node_search?scope=all): which titles, and in what order.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::API::node_search;
use MockRequest;

initEverything 'everything';

my $root  = $DB->getNode('root', 'user');
my $api   = Everything::API::node_search->new;
my $k     = join '', map { ('a' .. 'z')[$_] } $$ =~ /\d/g;    # letters, so it's one word of the index

my $search = sub {
  my ($text, $who) = @_;
  my $request = MockRequest->new(query_params => { q => $text, scope => 'all', limit => 10 });
  no warnings 'redefine';
  local *MockRequest::user = sub { return $APP->node_by_id(($who || $root)->{node_id}) };
  my $result = $api->search($request)->[1];
  is($result->{success}, 1, "looked for '$text'");
  return [ map { $_->{title} } @{ $result->{results} } ];
};

my @made;
END { $DB->nukeNode($DB->getNodeById($_), -1, 1) for @made }
my $make = sub { my ($title, $type) = @_; push @made, $DB->insertNode($title, $type || 'e2node', $root, {}); return $title };

$make->("$_ zorb$k") for 'A coming out', 'Birthday', 'Coming';
$make->("The zorb$k quux$k");
$make->("quux$k in a zorb$k");
$make->("A story of the zorb$k quux$k");
$make->("zorb$k quux$k lane");
$make->("Don't zorb$k");
$make->("Hidden zorb$k quux$k", 'restricted_superdoc');

subtest 'a title needs every word' => sub {
  is_deeply($search->("zorb$k quux$k"), [ "The zorb$k quux$k", "zorb$k quux$k lane", "A story of the zorb$k quux$k",
    "Hidden zorb$k quux$k", "quux$k in a zorb$k" ], 'the same but for an article, starts with it, has it, has the words');
  is($search->("zorb$k qu")->[-1], "quux$k in a zorb$k", 'also before the last word is typed out');
  is($search->("the zorb$k quux$k")->[0], "The zorb$k quux$k", 'a common word stops nothing');
  is_deeply($search->("story of the zorb$k"), ["A story of the zorb$k quux$k"], '... or several in the middle');
  is_deeply($search->("story zorb$k the"), ["A story of the zorb$k quux$k"], '... or one at the end');
  is_deeply($search->("don't zorb$k"), ["Don't zorb$k"], 'punctuation neither');
};

subtest 'when none has every word' => sub {
  my $found = $search->("zorb$k nothere$k");
  ok((grep { $_ eq "Coming zorb$k" } @$found), 'ones with some of them');
  is_deeply($search->("nothere$k"), [], 'or nothing');
  is_deeply($search->($_), [], 'or nothing') for '+-*', 'the', '???';
};

subtest 'who may see what' => sub {
  my $found = $search->("zorb$k quux$k", $DB->getNodeById($Everything::CONF->guest_user));
  is(scalar @$found, 4, 'a guest finds the e2nodes');
  ok(!(grep { /^Hidden/ } @$found), "but not an admins' page");
};

done_testing();
