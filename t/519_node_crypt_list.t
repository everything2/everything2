#!/usr/bin/perl -w
# The Node Crypt's list: a page at a time from the newest node on, and by title (#5162)

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::API::the_node_crypt;
use JSON;
use MockRequest;

initEverything('development-docker');
my $root = $DB->getNode('root', 'user');
my $base = 2_000_000_000 + ($$ % 100_000) * 1000;
my $name = "crypt list $$";

my $list = sub {
  my (%params) = @_;
  return Everything::API::the_node_crypt->new->show(MockRequest->new(node_id => $root->{node_id}, title => 'root',
    nodedata => $root, is_guest_flag => 0, is_admin_flag => 1, query_params => \%params))->[1];
};
my $bury = sub {
  my ($n, $title) = @_;
  $DB->sqlInsert('tomb', { node_id => $base + $n, type_nodetype => 1, title => $title, author_user => -1, killa_user => $root->{node_id} });
};
my $dig = sub { $DB->{dbh}->do('DELETE FROM tomb WHERE node_id >= ?', {}, 2_000_000_000) };

$dig->();
$bury->($_, "$name no. $_") for 1 .. 105;
$bury->(200, "$name 100% sure");
$bury->(201, undef);

subtest 'a page at a time, the newest node first' => sub {
  my $first = $list->(find => "$name no.");
  is($first->{count}, 105, 'how many there are in all');
  is($first->{page_size}, 100, 'how many are on a page');
  is(scalar @{ $first->{items} }, 100, 'a full page');
  is($first->{items}[0]{node_id}, $base + 105, 'from the newest');
  is($first->{items}[-1]{node_id}, $base + 6, 'down');
  is($first->{items}[0]{killa_title}, 'root', 'with who deleted it');
  is($first->{items}[0]{author_id}, undef, 'and no author for one that has none');

  my $second = $list->(find => "$name no.", startat => 100);
  is_deeply([ map { $_->{node_id} - $base } @{ $second->{items} } ], [ 5, 4, 3, 2, 1 ], 'the rest are on the second page');
  is($second->{startat}, 100, 'which says where it starts');
  is_deeply($list->(find => "$name no.", startat => 500)->{items}, [], 'nothing past the end');
  is($list->(find => "$name no.", startat => $_)->{startat}, 0, "$_ is the first page") for -5, 'x';
};

subtest 'one that has no copy of its data' => sub {
  my @said;
  local $SIG{__WARN__} = sub { push @said, "@_" };
  my $opened = $list->(opencoffin => $base + 1);
  ok(!$opened->{error}, 'opens') or diag($opened->{error});
  like(encode_json($opened), qr/\Q$name no. 1\E"/, 'with its title');
  is_deeply(\@said, [], 'and nothing in the log');
};

subtest 'by title' => sub {
  is_deeply([ map { $_->{title} } @{ $list->(find => "$name 100%")->{items} } ], ["$name 100% sure"], 'a % is only a %');
  is($list->(find => "crypt_list $$")->{count}, 0, 'and a _ only a _');
  is($list->(find => "$name' OR '1'='1")->{count}, 0, 'and a quote only a quote');
  my $all = $list->();
  cmp_ok($all->{count}, '>=', 107, 'without one, everything');
  # Other tests delete nodes meanwhile
  my $next = $list->(startat => 1);
  is($next->{startat}, 1, '... on every page');
  cmp_ok($next->{count}, '>=', $all->{count}, '... which all say how many');
  ok((grep { $_->{node_id} == $base + 201 } @{ $all->{items} }), 'also a node with no title');
};

$dig->();
done_testing();
