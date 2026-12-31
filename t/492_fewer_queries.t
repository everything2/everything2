#!/usr/bin/perl -w
# Pages ask the database for each thing once: nodes looked up by name come from the cache, and the
# New Writeups list finds out which entries you voted on in one go.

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
my $APP    = $Everything::APP;
my $member = TestSeed::make_user($DB, $APP, label => 'fq-m', password => 'blah');

# How many selects $code makes
sub selects {
    my ($code) = @_;
    my $count = 0;
    no warnings 'redefine';
    my %real = map { $_ => Everything::NodeBase->can($_) } qw(sqlSelect sqlSelectMany getNodeCursor);
    no strict 'refs';    ## no critic (ProhibitNoStrict)
    local *{"Everything::NodeBase::sqlSelect"}     = sub { $count++; goto &{ $real{sqlSelect} } };
    local *{"Everything::NodeBase::sqlSelectMany"} = sub { $count++; goto &{ $real{sqlSelectMany} } };
    local *{"Everything::NodeBase::getNodeCursor"} = sub { $count++; goto &{ $real{getNodeCursor} } };
    $code->();
    return $count;
}

subtest 'a node looked up by a fixed name is asked for by its exact title' => sub {
    # The cache is by exact title and MySQL ignores case, so another spelling works but is never cached
    my (%asked, @wrong);
    foreach my $file (split /\n/, qx{grep -rlE 'getNode|node_by_name' $FindBin::Bin/../ecore --include=*.pm}) {
        open(my $fh, '<', $file) or die "$file: $!";
        my $text = do { local $/; <$fh> };
        $asked{"$2\t$4"} //= $file while $text =~ /(?:getNode|node_by_name)\(\s*(['"])([^'"\$\@]+)\1\s*,\s*(['"])(\w+)\3/g;
    }
    cmp_ok(scalar keys %asked, '>', 50, 'found the names');
    foreach my $asked (sort keys %asked) {
        my $node = $DB->getNode(split /\t/, $asked) or next;
        push @wrong, "$asked is '$node->{title}' ($asked{$asked})" if $node->{title} ne (split /\t/, $asked)[0];
    }
    is_deeply(\@wrong, [], 'each as it is spelled');
};

subtest 'loading a node' => sub {
    my $id = $member->{node_id};
    my $node;
    is(selects(sub { $node = $DB->getNodeById($id, 'force') }), 2, 'takes one query for the node and its version, and one for the rest');
    ok(!exists $node->{version_read}, '... which is not part of the node');
    my $version = $DB->sqlSelect('version', 'version', 'version_id = ?', undef, [$id]);
    is($DB->{cache}{version}{$id}, $version, 'it is kept with its version');
};

subtest 'whether someone is an editor' => sub {
    my %is = (genericeditor => 1, root => 1, normaluser1 => 0, 'Guest User' => 0);
    foreach my $name (sort keys %is) {
        my $user = $DB->getNode($name, 'user');
        is($APP->get_blessed_node($user)->is_editor ? 1 : 0, $is{$name}, $name);
        is(selects(sub { $APP->get_blessed_node($user)->is_editor for 1 .. 20 }), 0, '... and asking again costs nothing');
    }
};

subtest 'New Writeups marks the ones you voted on' => sub {
    my @recent = map { { node_id => 900_100_000 + $_, title => "thing $_", author => { node_id => 1, title => 'someone' },
        notnew => 0, is_junk => 0, is_log => 0 } } 1 .. 30;
    my $real_stash = \&Everything::NodeBase::stashData;
    no warnings 'redefine';
    local *Everything::NodeBase::stashData = sub { return $_[1] eq 'newwriteups' ? [map { { %$_ } } @recent] : $real_stash->(@_) };

    my $other = $DB->getNode('normaluser1', 'user');
    my @mine = (900_100_002, 900_100_005);
    my $vote = sub { my ($user, $id) = @_; $DB->sqlInsert('vote', { vote_id => $id, voter_user => $user->{node_id}, weight => -1 }) };
    $vote->($member, $_) for @mine;
    $vote->($other, 900_100_003);

    my $list;
    my $many = selects(sub { $list = $APP->get_blessed_node($member)->new_writeups });
    is_deeply([map { $_->{node_id} } grep { ${ $_->{hasvoted} } } @$list], \@mine, 'yours, up or down, and nobody else\'s');
    my $few = selects(sub { $APP->get_blessed_node($member)->new_writeups(2) });
    is($many, $few, 'thirty take as many queries as two');

    my $guest = $APP->node_by_name('Guest User', 'user')->new_writeups;
    is(scalar(grep { exists $_->{hasvoted} } @$guest), 0, 'a guest\'s list doesn\'t say');
    is_deeply($APP->get_blessed_node($member)->voted_on, {}, 'and no writeups means no votes');

    $DB->sqlDelete('vote', 'vote_id BETWEEN 900100001 AND 900100030');
};

# The statements $code runs, with what's in them. Some of DBI's calls run others of them, so only the outermost counts.
our $counting = 0;
my @ran;
{
    no warnings 'redefine';
    no strict 'refs';    ## no critic (ProhibitNoStrict)
    my $execute = DBI::st->can('execute');
    *DBI::st::execute = sub { push @ran, join '|', map { $_ // 'NULL' } $_[0]{Statement}, @_[1 .. $#_] if $counting; goto &$execute };
    foreach my $name (qw(selectall_arrayref selectrow_array selectrow_arrayref do)) {
        my $call = DBI::db->can($name);
        *{"DBI::db::$name"} = sub {
            goto &$call if !$counting || ref $_[1];
            push @ran, join '|', map { $_ // 'NULL' } @_[1, 3 .. $#_];
            local $counting = 0;
            return $call->(@_);
        };
    }
}

sub statements {
    my ($code) = @_;
    @ran = ();
    local $counting = 1;
    $code->();
    return @ran;
}

subtest 'a page asks for nothing twice' => sub {
    my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
    my $root  = $DB->getNode('root', 'user');
    my $e2node = $DB->insertNode("Asked once $$", 'e2node', $root, {});
    my $other  = $DB->insertNode("Asked once too $$", 'e2node', $root, {});
    $DB->sqlInsert('links', { from_node => $e2node, to_node => $other, linktype => $DB->getNode('firmlink', 'linktype')->{node_id}, hits => 0, food => 0 });

    foreach my $address ("/node/$e2node", "/node/$member->{node_id}", "/title/Asked+once+$$") {
        $route->get(undef, $address) for 1 .. 3;
        # Another test can change a node meanwhile, which is then read again. A page that asks twice always does.
        my ($asked, @twice);
        for (1 .. 3) {
            my %times;
            $times{$_}++ for grep { !/FROM version/ } statements(sub { $route->get(undef, $address) });
            $asked ||= keys %times;
            @twice = grep { $times{$_} > 1 } sort keys %times or last;
        }
        cmp_ok($asked, '>', 1, "$address asks for something");
        is_deeply(\@twice, [], '... and once each');
    }
    $DB->nukeNode($DB->getNodeById($_), -1, 1) for $e2node, $other;
};

subtest 'who C!ed the writeups of a page' => sub {
    my $class = 'Everything::Node::writeup';
    my ($one, $two, $none) = (900_200_001 .. 900_200_003);
    my ($root, $editor) = map { $DB->getNode($_, 'user') } qw(root genericeditor);
    $DB->sqlDelete('coolwriteups', "coolwriteups_id IN ($one, $two)");
    $DB->sqlInsert('coolwriteups', { coolwriteups_id => $$_[0], cooledby_user => $$_[1], tstamp => $$_[2] })
        for [$one, $root->{node_id}, '2020-01-02'], [$one, $editor->{node_id}, '2020-01-01'], [$two, $root->{node_id}, '2020-01-03'], [$two, 900_200_009, '2020-01-01'];
    my $who = sub { return { node_id => $_[0]{node_id} + 0, title => $_[0]{title}, type => 'user' } };
    my $cools;
    is(scalar(statements(sub { $cools = $class->cools_of($one, $two, $none) })), 1, 'is asked for once');
    is_deeply($cools, { $one => [ $who->($editor), $who->($root) ], $two => [ $who->($root) ] }, 'the first of them first, without accounts that are gone');
    is_deeply($class->cools_of, {}, 'and no writeups means none');
    $DB->sqlDelete('coolwriteups', "coolwriteups_id IN ($one, $two)");
};

subtest 'the parameters of a node' => sub {
    my $node = $APP->get_blessed_node($member);
    $DB->{cache}->resetCache;
    is(scalar(statements(sub { $node->parameter($_) for qw(prevent_nuke disable_bookmark hide_chatterbox_staff_symbol prevent_nuke) })), 1, 'are read together');
    $DB->setNodeParam($node->node_id, 'prevent_nuke', 1);
    is($node->parameter('prevent_nuke'), 1, 'one that was just set is there');
    is($node->parameter('Prevent_Nuke'), 1, '... in any case');
    is_deeply($DB->getNodeParams($node->node_id), { prevent_nuke => 1 }, '... and in the list');
    $DB->deleteNodeParam($node->node_id, 'prevent_nuke');
    is($node->parameter('prevent_nuke'), undef, 'and gone when it is taken off');
};

TestSeed::cleanup($DB);
done_testing();
