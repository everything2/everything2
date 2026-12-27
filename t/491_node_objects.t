#!/usr/bin/perl
# A node object: made from a row, asked through its methods, and never a hash
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';
use Test::More;
use Everything;
use Everything::Node::document;
use Everything::Node::e2node;
use Everything::Node::user;

initEverything 'everything';

my $row = { node_id => 7, title => 'Tea', type_nodetype => 7, doctext => 'Leaves' };
my $node = Everything::Node::document->new($row);
is($node->title, 'Tea', 'a node answers from the row it was made from');
is($node->NODEDATA, $row, '  which is the same row, not a copy');
ok(!eval { Everything::Node::document->new($_); 1 }, "there's no node without one") foreach undef, 7;

{
    my @warned;
    local $SIG{__WARN__} = sub { push @warned, @_ };
    my $line = __LINE__ + 1;
    is($node->{title}, undef, 'used as a hash it has nothing in it');
    is(scalar @warned, 1, '  and the log gets a line');
    like($warned[0], qr/used as a hash at \Q$0\E line $line/, '  that says where');
}
ok($node, 'a node is true');
ok($node == $node && $node != Everything::Node::document->new($row), '  and equal only to itself');

is(Everything::Node::document->new($row)->is_group, 0, "a document isn't a group");
is(Everything::Node::e2node->new({ %$row, group => [] })->is_group, 1, '  but an e2node is');

# An e2node's members are its writeups; anything else in the group is left out
my $writeup = $DB->sqlSelect('writeup_id', 'writeup JOIN node ON node_id=writeup_id', '', 'LIMIT 1');
SKIP: {
    skip 'no writeup here', 2 unless $writeup;
    my $e2node = Everything::Node::e2node->new({ %$row, group => [ $writeup, $DB->getNode('root', 'user')->{node_id}, 999_999_999 ] });
    is_deeply([ map { $_->node_id } @{ $e2node->group } ], [$writeup], 'an e2node shows its writeups');
    is_deeply([ map { $_->node_id } @{ $e2node->flatgroup } ], [$writeup], '  flat as well');
}

my $user = $APP->node_by_name('root', 'user');
my $vars = $user->VARS;
is($user->VARS, $vars, "a member's settings are read once");
$user->clear_VARS;
isnt($user->VARS, $vars, '  and again after clear_VARS');

done_testing();
