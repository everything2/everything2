#!/usr/bin/perl -w
# Everything::Links: the addresses of nodes and the [links] members write. How a title is escaped is
# in t/103, and that every address is read back right in t/440.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::Links;
use TestSeed;

initEverything('development-docker');
my $L    = 'Everything::Links';
my $root = $APP->node_by_name('root', 'user');

subtest 'where a node is' => sub {
    is($root->path, '/user/root', 'a user');
    is($L->path(type => 'e2node', title => 'tea & cake'), '/title/tea+%26+cake', 'an e2node');
    is($L->path(type => 'writeup', title => 'tea (idea)', author => 'root', node_id => 5), '/user/root/writeups/tea', 'a writeup, without its type');
    is($L->path(type => 'draft', title => 'tea (idea)', author => 'root', node_id => 5), '/user/root/writeups/tea+%28idea%29', 'a draft keeps what is in its title');
    is($L->path(type => 'writeup', title => 'tea (idea)', node_id => 5), '/node/5', 'a writeup by nobody we know');
    is($L->path(type => 'document', title => 'tea', node_id => 5), '/node/5', 'most types go by id');
    is($L->path(type => 'superdoc', title => 'tea', node_id => 5, by_title => 1), '/node/superdoc/tea', 'unless every title is different');

    my $front = $APP->node_by_id($Everything::CONF->default_node);
    is($front->canonical_url, '/', "a front page has the site's own address");
    isnt($front->path, '/', 'and still one as a node');
};

subtest 'parameters' => sub {
    is($L->with_query('/x', {}), '/x', 'none');
    is($L->with_query('/x', { b => 'c d', a => '&' }), '/x?a=%26&b=c%20d', 'always in the same order');
    is($L->with_query('/x', { a => undef }), '/x?a=', 'one with nothing in it');
};

subtest 'links to one writeup' => sub {
    is($L->in_text('[tea[by nobody at all]]'), q{<a href="/title/tea#" title="tea" class='populated' >tea</a>}, 'by someone who is not here');
    my $id = $root->node_id;
    is($L->in_text('[tea[by ROOT]|this]'), qq{<a href="/title/tea?author_id=$id#root" title="tea" class='populated' >this</a>}, 'their name as they write it');

    my $row = TestSeed::make_user($DB, $APP, label => q{o'brien & co});
    like($L->in_text("[tea[by $row->{title}]]"), qr{\?author_id=$row->{node_id}#}, 'someone whose name has more than letters in it');
    is($L->in_text('[root[ user ]]'), q{<a href="/user/root" title="root" class='populated' >root</a>}, 'spaces around the type do no harm');
};

subtest 'a link to a node' => sub {
    is($L->to($root), '<a href="/user/root">root</a>', 'as HTML');
};

subtest 'short addresses' => sub {
    is_deeply([ map { $L->from_short($L->short($_) =~ s{.*/}{}r) } 1, 48, 49, 2_213_577 ], [ 1, 48, 49, 2_213_577 ], 'lead back to the same node');
    is($L->from_short($_->[0]), undef, $_->[1]) for [ 'l0l', 'one that was typed wrong' ], [ '', 'nothing' ], [ undef, 'nothing at all' ];
};

done_testing();
