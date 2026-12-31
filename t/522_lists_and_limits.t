#!/usr/bin/perl -w
# What lists show to whom, and how much one request can ask for

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use WriteTest;

my $t = WriteTest->new('limits') or plan skip_all => 'app.psgi unavailable';
my ($DB, $APP) = ($t->DB, $t->APP);
my $id = $t->member(GP => 1000);
my $level = sub { my ($who, $level) = @_; return $DB->sqlInsert('nodeparam', { node_id => $who, paramkey => 'level_override', paramvalue => $level }) };
$t->at_end(sub { $DB->sqlDelete('nodeparam', "node_id=$id") });
$level->($id, 5);
my $type = sub { return $DB->getType($_[0])->{node_id} };

subtest 'bookmarks on a homenode' => sub {
    my $e2node = $t->node('open', 'e2node');
    my $own    = $t->node('staff', 'oppressor_document');
    $DB->sqlInsert('links', { from_node => $id, to_node => $_, linktype => $DB->getNode('bookmark', 'linktype')->{node_id} }) for $e2node, $own;
    my $names = sub {
        my $r = $t->get($_[0], "/api/users/$id");
        return [ sort map { $_->{title} } @{ ($r->{user} || $r)->{bookmarks} || [] } ];
    };
    is_deeply($names->(undef), [ $t->title($e2node) ], 'a guest sees the ones a guest can open');
    is_deeply($names->($t->editor), [ sort map { $t->title($_) } $e2node, $own ], 'an editor also the one for editors');
    $DB->sqlDelete('links', "from_node=$id");
};

subtest 'types in lists' => sub {
    require Everything::API::list_nodes;
    my $hidden = sub { return Everything::API::list_nodes::hidden_types($APP->node_by_id($_[0])) };
    ok($hidden->($id)->{$_}, "$_ is left out for a member who can't read them") for qw(oppressor_document oppressor_superdoc restricted_superdoc);
    ok(!$hidden->($id)->{$_}, "$_ is listed") for qw(document superdoc usergroup);
    ok(!$hidden->($t->editor)->{$_}, "an editor has $_") for qw(oppressor_document oppressor_superdoc);
};

subtest 'one message' => sub {
    my $friend = $t->member;
    my $say = sub { return $t->post($id, '/api/chatter/create', { message => $_[0] }) };
    my $name = $t->title($friend) =~ s/ /_/gr;
    ok($say->("/msg $name hello there")->{success}, 'to one person');
    is($t->messages($friend, 'hello there'), 1, '... arrives');
    ok(!$say->('/msg {' . join(' ', ($name) x 21) . '} hello all')->{success}, 'to twenty-one it does not go');
    ok(!$say->("/msg $name " . 'long ' x 250)->{success}, '... nor one of 1,250 characters');
    is($t->messages($friend, 'hello all') + $t->messages($friend, 'long%'), 0, '... to anyone');
};

subtest 'a macro' => sub {
    my $editor = $APP->node_by_id($t->editor);
    my $r = Everything::Chat->new(user => $editor, settings => { chatmacro_again => '/say /macro again' })->run('/macro again');
    ok(!$r->{success}, 'does not run a macro');
    like($r->{error}, qr/can't run a macro/, '... and says so');
};

subtest 'a star' => sub {
    my $friend = $t->member;
    my $give = sub { return $t->post($id, '/api/giftshop/star', { recipient => $t->title($friend), color => 'Blue', reason => $_[0] }) };
    ok(!$give->('so ' x 100)->{success}, 'has a reason of 255 characters at most');
    my $r = $give->('of the soup');
    ok($r->{success}, 'is given') or diag explain $r;
    is($t->messages($friend, '%because "of the soup"%'), 1, '... and they hear of it');
    $DB->sqlInsert('messageignore', { messageignore_id => $friend, ignore_node => $id });
    ok($give->('of the salad')->{success}, "one to someone who doesn't want their messages too");
    is($t->messages($friend, '%salad%'), 0, '... without one');
    is($t->field('stars', 'user', "user_id=$friend"), 2, '... both count');
    $DB->sqlDelete('messageignore', "messageignore_id=$friend");
};

subtest 'polls and new writeups' => sub {
    my $out = $t->member;
    my $ask = sub { return $t->post($out, '/api/poll_creator/create', { title => $t->stamp . $_[0], question => 'Tea?', options => [ 'Yes', 'No' ] }) };
    my $made = $ask->('one');
    ok($made->{success}, 'a member makes a poll') or diag explain $made;
    $DB->sqlInsert('nodelock', { nodelock_node => $out, nodelock_user => $t->root, nodelock_reason => 'test' });
    ok(!$ask->('two')->{success}, 'not one whose account is locked from publishing');
    $DB->sqlDelete('nodelock', "nodelock_node=$out");
    $t->adopt($t->field('node_id', 'node', 'title=' . $DB->quote($t->stamp . 'one')));

    cmp_ok($t->get(undef, '/api/newnodes?records=1000')->{records}, '==', 100, 'a guest gets a hundred new writeups at most');
};

subtest 'word of a bookmark' => sub {
    my $author  = $t->member;
    my $writeup = $t->writeup($t->node('marked', 'e2node'), $author);
    my $mark = sub { return $t->post($id, "/api/cool/bookmark/$writeup", {}) };
    is($mark->()->{bookmarked}, 1, 'a member bookmarks a writeup');
    is($t->messages($author, '%was bookmarked by%'), 1, '... and its author hears of it');
    is($mark->()->{bookmarked}, 0, 'they let it go');
    is($mark->()->{bookmarked}, 1, '... and bookmark it again');
    is($t->messages($author, '%was bookmarked by%'), 1, '... which is no news');
    $DB->sqlDelete('links', "from_node=$id");
};

subtest 'levels of recent visitors' => sub {
    my $count = sub { return { map { $_->{level} => $_->{count} } @{ $t->get(undef, '/api/level_distribution')->{levels} } } };
    my @new = map { $t->member(lasttime => '2099-01-01 00:00:00') } 1 .. 3;
    $level->($new[0], 97);
    my $levels = $count->();
    is($levels->{97}, 1, 'the one given a level is counted at it');
    cmp_ok($levels->{0}, '>=', 2, '... and the others at theirs');
    $DB->sqlDelete('nodeparam', "node_id=$new[0]");
};

done_testing;
