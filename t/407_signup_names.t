#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 407_signup_names.t
#
# Which names a new account may have (#4953): through POST /api/signup, and the
# same answer from the "is this name free" check the form asks. A name is taken
# by any member, usergroup or page of the site called that, with spaces or
# underscores, in capitals or not. t/063 has the rest of signing up.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use WriteTest;

my $t = WriteTest->new('name') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;

my $tail = $$ % 100_000;
my %email = map { $_ => "wt-$tail-$_\@example.com" } 1 .. 3;
my $accounts = sub { my ($name) = @_; return $t->count('node', 'title=' . $DB->quote($name) . ' AND type_nodetype=' . $DB->getType('user')->{node_id}) };
my $sign_up = sub {
    my ($name, $email) = @_;
    my $r = $t->post(undef, '/api/signup', { username => $name, password => 'a long password', email => $email || $email{3} });
    $t->adopt($DB->getNode($name, 'user')->{node_id}) if $r->{success};
    return $r;
};
my $free = sub { my ($name) = @_; return $t->get(undef, '/api/user/available/' . uri_escape_utf8($name)) };

# A member, a usergroup and a page whose names have a space in them, or an underscore
my $member = $t->member(title => "wt $tail spaced");
my $lined  = $t->member(title => "wt_${tail}_lined");
my $group  = $t->node('group', 'usergroup');
$DB->sqlUpdate('node', { title => "wt $tail group" }, "node_id=$group");

subtest 'names that are taken' => sub {
    my @taken = (
        [ "wt $tail spaced"   => "a member's name" ],
        [ "WT $tail Spaced"   => '... in capitals' ],
        [ "wt_${tail}_spaced" => '... with underscores for the spaces' ],
        [ "wt $tail lined"    => 'a name with underscores, with spaces for them' ],
        [ "wt $tail group"    => "a usergroup's name" ],
        [ "wt_${tail}_group"  => '... with underscores' ],
        [ 'root'              => "an admin's name" ],
        [ 'gods'              => "the admins' group" ],
        [ 'Content Editors'   => "the editors' group" ],
        [ 'content_editors'   => '... with an underscore' ],
        [ 'Guest User'        => "the guest's name" ],
        [ 'Sign up'           => "a page's name" ],
        [ 'superdoc'          => "a node type's name" ],
    );
    my %before = map { $_->[0] => $accounts->($_->[0]) } @taken;
    for my $case (@taken) {
        my ($name, $what) = @$case;
        is($sign_up->($name)->{error}, 'username_taken', "$what: '$name'");
        is($free->($name)->{available}, 0, '... as the form is told');
        is($accounts->($name), $before{$name}, '... and no account is made');
    }
};

subtest "names that aren't names" => sub {
    my @bad = ([ '' => 'empty' ], [ 'x' x 21 => 'too_long' ], [ "wt [$tail]" => 'bad_characters' ], [ '!!!' => 'no_letters' ],
        [ " wt $tail" => 'edge_space' ], [ "wt  $tail" => 'double_space' ], [ "wt $tail a_b" => 'mixed_separators' ]);
    for my $case (@bad) {
        my ($name, $problem) = @$case;
        my $r = $sign_up->($name);
        is_deeply([ @{$r}{qw(error problem)} ], [ 'invalid_username', $problem ], "'$name' is refused: $problem");
        is($t->status, 200, '... as an answer, not an error');
        is($accounts->($name), 0, '... and no account is made') if length $name;
        is($free->($name)->{problem}, $problem, '... as the form is told') if length $name;
    }
};

subtest 'a name that is free' => sub {
    my $name = "wt $tail new";
    is($free->($name)->{available}, 1, 'the form is told so');
    my $r = $sign_up->($name, $email{1});
    is($r->{success}, 1, 'and it makes an account') or diag(explain($r));
    is($accounts->($name), 1, '... with that name');
    my $id = $DB->getNode($name, 'user')->{node_id};
    is($t->field('email', 'user', "user_id=$id"), $email{1}, '... and address');
    is_deeply($t->balances($id), { GP => 0, experience => 0, votesleft => 0, karma => 0, sanctity => 0 }, '... and nothing in its account');
    is($free->($name)->{available}, 0, 'the name is then taken');
    is($sign_up->("wt_${tail}_new", $email{2})->{error}, 'username_taken', '... with underscores too');
};

$t->nobody_visited;
done_testing();
