#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Emailed links, which types a member makes through the generic form, e2node titles, and the
# fields the admin node editor offers.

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
my $member = TestSeed::make_user($DB, $APP, label => 'member', password => 'first-pass', email => 'member@example.com');
my $admin  = $DB->getNode('root', 'user');
my $tag    = $$ . time();

# Emailed links
my $fresh = sub { return $DB->getNodeById($member->{node_id}, 'force') };
my $check = sub {
    my ($user, $expiry) = @_;
    return $APP->get_blessed_node($user)->use_password_link('reset', $expiry, 'second-pass', Everything::Password::link_token($user->{salt}, 'second-pass', 'reset', $expiry // ''));
};
is($check->($fresh->(), $_ // ''), 0, 'a link needs an expiry: ' . ($_ // 'none')) for undef, 0, 'never', '99999999999';
is($check->($fresh->(), time() - 5), 0, 'a link that has expired is refused');
is($check->({ %{ $fresh->() }, salt => '' }, time() + 600), 0, 'a link is made from the account it is for');
is($check->($fresh->(), time() + 600), 1, 'a current link works');

# The generic form
my @made;
my $create = sub {
    my ($user, $type, $title) = @_;
    my $r = $route->post($user, '/api/node/create', { nodename => $title, title => $title, type => $type });
    push @made, $r->{node_id} if $r->{success} && $r->{node_id};
    return $r->{success} ? 1 : 0;
};
is($create->($member, 'e2node', "New e2node $tag"), 1, 'a member makes an e2node');
is($create->($member, 'draft', "New draft $tag"), 1, '...and a draft');
is($create->($member, $_, "New $_ $tag"), 0, "...but not a $_") for qw(writeup room e2poll);
is($create->($admin, 'room', "New room $tag"), 1, 'an admin makes a room');

# E2node titles
my $r = $route->post($member, '/api/e2nodes/create', { title => "  Two   words [$tag] " });
push @made, $r->{node_id} if $r->{node_id};
is($r->{title}, Everything::Node->clean_title("  Two   words [$tag] ", 1), 'a title is tidied like any other form\'s')
    or diag explain $r;
my $before = $DB->sqlSelect('MAX(node_id)', 'node', "author_user=$member->{node_id}");
$route->post($member, '/api/e2nodes/create', { title => $_ }) for '', '   ', 'x' x 300;
is($DB->sqlSelect('MAX(node_id)', 'node', "author_user=$member->{node_id}"), $before, 'an empty or endless title makes nothing');

# The admin node editor
my $editor = "/api/admin/node/$member->{node_id}/basicedit";
$r = $route->get($admin, $editor);
my %offered = map { $_ => 1 } keys %{ $r->{fields} || {} };
ok($offered{realname}, 'the editor offers the real name') or diag explain [sort keys %$r];
ok(!$offered{$_}, "...not the $_ column") for qw(passwd salt);
$r = $route->post($admin, $editor, { fields => { realname => 'Pat', salt => 'x' } });
ok($r->{success}, 'an edit is saved') or diag explain $r;
my $now = $fresh->();
is($now->{realname}, 'Pat', '...the real name');
isnt($now->{salt}, 'x', '...and nothing it does not offer');

for my $id (@made) {
    my $node = $DB->getNodeById($id, 'force') or next;
    $DB->nukeNode($node, -1, 0, 1);
    $DB->sqlDelete('tomb', 'node_id=' . int($id));
}

done_testing();
