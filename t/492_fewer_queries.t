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

TestSeed::cleanup($DB);
done_testing();
