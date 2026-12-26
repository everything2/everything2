#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 466_homenode_pages.t
#
# A member's homenode: what anyone sees, what only they and the staff see, what
# they have chosen to hide, and the forms for changing it.
# (Usergroups, categories and daily votes are in t/240; locks and forwarding in t/270.)
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use JSON;
use Everything;
use PageTest;

my $t = PageTest->new('home') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;

# Whose homenode it is. They're the one reading it only as "owner".
my $owner  = $t->someone(owner => $t->member(GP => 25, email => 'private@example.com'));
my $member = $t->id_of('member');
$t->someone(chanop => $t->chanop);
my $EVERYONE = 'guest member owner chanop editor admin';

$DB->sqlUpdate('user', { realname => 'Pat Private' }, "user_id=$owner");
$DB->sqlUpdate('document', { doctext => 'I like [soup]' }, "document_id=$owner");
$t->fresh($owner);
$t->set_vars($owner, mission => 'Soup', motto => 'More soup');

subtest 'who sees what' => sub {
    is($t->who_gets($owner, 'display', 'user'), $EVERYONE, 'everyone can read a homenode');
    $t->set_vars($owner, ipaddy => '192.0.2.77', browser => 'Lynx/2.8', infected => 1);
    my %private = ('user.realname' => 'Pat Private', 'user.email' => 'private@example.com');
    my %staff   = ('user.lastip' => '192.0.2.77', 'user.browser' => 'Lynx/2.8', 'user.ip_blacklisted' => 0, 'user.ignoring' => [], 'user.ignored_by' => []);
    # name => [ sees their email and real name, sees their address and browser, sees the bot flag ]
    my %may = (guest => [ 0, 0, 0 ], member => [ 0, 0, 0 ], owner => [ 1, 0, 0 ], chanop => [ 0, 1, 0 ], editor => [ 0, 1, 1 ], admin => [ 1, 1, 1 ]);
    for my $name (qw(guest member chanop editor admin owner)) {    # the owner's own visit replaces their address, so last
        my ($private, $staff, $infected) = @{ $may{$name} };
        my %expect = ('user.title' => $t->title($owner), 'user.doctext' => 'I like [soup]', 'user.mission' => 'Soup', 'user.motto' => 'More soup', is_own => $name eq 'owner' ? 1 : 0,
            is_infected => $infected, 'viewer.is_guest' => $name eq 'guest' ? 1 : 0, (map { $_ => $private ? $private{$_} : '(not sent)' } keys %private), (map { $_ => $staff ? $staff{$_} : '(not sent)' } keys %staff));
        my $page = $t->data($name => $owner);
        $t->has($page, \%expect, "$name: " . join(', ', 'the profile', $private ? 'their name and email' : (), $staff ? 'where they last came from' : ()));
        my $json = encode_json($page);
        unlike($json, qr/passwd|validationkey|"salt"/, 'and no password');
        unlike($json, qr/private\@example/, 'nor their email anywhere in it') unless $private;
        unlike($json, qr/192\.0\.2\.77/, 'nor their address')                 unless $staff;
    }
};

subtest 'staff see who ignores whom' => sub {
    $DB->sqlInsert('messageignore', { messageignore_id => $owner, ignore_node => $member });
    $t->at_end(sub { $DB->sqlDelete('messageignore', "messageignore_id=$owner OR ignore_node=$owner") });
    $t->sends(editor => $owner, 'display', { 'user.ignoring.#' => 1, 'user.ignoring.0.title' => $t->title($member), 'user.ignored_by.#' => 0 }, 'who they ignore');
    $t->sends(editor => $member, 'display', { 'user.ignoring.#' => 0, 'user.ignored_by.#' => 1, 'user.ignored_by.0.title' => $t->title($owner) }, 'and who ignores them');
};

subtest 'what they have in a registry' => sub {
    my $registry = $t->node('favorite soup', 'registry', $owner);
    my $quiet    = $t->node('shoe size', 'registry', $owner);
    $DB->sqlInsert('registration', { from_user => $owner, for_registry => $_->[0], data => $_->[1], comments => $_->[2], in_user_profile => $_->[3] }) for [ $registry, 'leek', 'with bread', 1 ], [ $quiet, '9', '', 0 ];
    $t->at_end(sub { $DB->sqlDelete('registration', "from_user=$owner") });

    my %shown = ('user.registrations.#' => 1, 'user.registrations.0.registry.title' => $t->title($registry), 'user.registrations.0.data' => 'leek', 'user.registrations.0.comments' => 'with bread');
    $t->sends($_ => $owner, 'display', \%shown, "$_: the ones they put on their homenode") for qw(owner chanop);
    $t->sends(guest => $owner, 'display', { 'user.registrations' => [] }, 'none for a guest');
    $t->sends(member => $owner, 'display', { 'user.registrations' => [], is_ignored => 1 }, 'nor for someone they ignore, who is told so');
    $DB->sqlDelete('messageignore', "messageignore_id=$owner");
    $t->sends(member => $owner, 'display', { %shown, is_ignored => 0 }, 'until they stop');
};

subtest 'between the reader and them' => sub {
    my %link = (from_node => $member, to_node => $owner, linktype => $DB->getNode('favorite', 'linktype')->{node_id});
    $t->sends(member => $owner, 'display', { is_favorited => 0, message_count => 0 }, 'nothing yet');
    $DB->sqlInsert('links', \%link);
    $DB->sqlInsert('message', { for_user => $member, author_user => $owner, msgtext => 'Try the soup' }) for 1 .. 2;
    $t->at_end(sub { $DB->sqlDelete('message', "author_user=$owner") });
    $t->sends(member => $owner, 'display', { is_favorited => 1, message_count => 2 }, 'a favorite, and messages from them');
    $t->sends($_ => $owner, 'display', { is_favorited => 0, message_count => 0 }, "which are no business of a $_") for qw(guest chanop);
    $t->set_vars($member, hidemsgyou => 1);
    $t->sends(member => $owner, 'display', { message_count => 0 }, 'the count goes when the reader has turned it off');
};

subtest 'what they have written' => sub {
    $t->sends(guest => $owner, 'display', { 'user.lastnoded' => '(not sent)', recent_writeup_count => '(not sent)', 'user.cools_spent' => 0 }, 'nothing yet');
    my $e2node = $t->node('soup', 'e2node');
    my $old = $t->writeup($e2node, $owner, publishtime => '2001-01-01 00:00:00');
    my $new = $t->writeup($t->node('stew', 'e2node'), $owner);
    $DB->sqlUpdate('node', { createtime => '2001-01-01 00:00:00' }, "node_id=$old");
    $DB->sqlInsert('coolwriteups', { coolwriteups_id => $new, cooledby_user => $owner });
    $t->at_end(sub { $DB->sqlDelete('coolwriteups', "cooledby_user=$owner") });
    $t->sends(guest => $owner, 'display', { 'user.lastnoded.writeup.node_id' => $new, 'user.lastnoded.e2node.title' => $t->stamp . ' stew', 'user.cools_spent' => 1 }, 'the latest one, and the C!s they have spent');

    $t->set_vars($owner, showrecentwucount => 1, nwriteupsupdate => undef, numwriteups => undef);
    $t->sends(member => $owner, 'display', { recent_writeup_count => 1 }, "this year's, when they choose to say");
    is($t->vars($owner)->{numwriteups}, 2, 'and how many there are in all is counted again');
    $t->set_vars($owner, numwriteups => 1);
    $t->data(member => $owner);
    is($t->vars($owner)->{numwriteups}, 1, 'though not more than once an hour');

    $t->set_vars($owner, hidelastnoded => 1, hidelastseen => 1);
    $t->sends(guest => $owner, 'display', { 'user.lastnoded' => '(not sent)', lastnoded => '(not sent)', 'user.hidelastseen' => 1, 'user.lasttime' => '(not sent)' }, 'the latest one, and when they were last here, can be hidden');
};

subtest 'the picture' => sub {
    $t->sends(guest => $owner, 'display', { 'user.imgsrc_url' => '(not sent)' }, 'none');
    $DB->sqlUpdate('user', { imgsrc => "$owner.png" }, "user_id=$owner");
    $DB->{cache}->incrementGlobalVersion($t->fresh($owner));
    like($t->data(guest => $owner)->{user}{imgsrc_url}, qr/\Q$owner.png\E/, 'one they have put up');
};

subtest 'opening your own homenode brings your posting rights up to date' => sub {
    $t->set_vars($owner, can_weblog => '1,2,3');
    $t->data(member => $owner);
    is($t->vars($owner)->{can_weblog}, '1,2,3', "a visitor doesn't touch them");
    $t->data(owner => $owner);
    ok(!$t->vars($owner)->{can_weblog}, 'groups they are not in are gone');
};

subtest 'the edit form' => sub {
    is($t->who_gets($owner, 'edit', 'user_edit'), 'owner admin', 'is theirs and the admins');
    my %saved = ('user.node_id' => $owner, 'user.realname' => 'Pat Private', 'user.email' => 'private@example.com', 'user.doctext' => 'I like [soup]', 'user.mission' => 'Soup', 'user.motto' => 'More soup', 'user.imgsrc' => "$owner.png");
    $t->set_vars($owner, pending_email => 'new@example.com', pending_email_expiry => time + 3600);
    $t->sends(owner => $owner, 'edit', { %saved, 'user.pending_email' => 'new@example.com', can_have_image => 0 }, 'starts with what they saved, and the address they have yet to confirm');
    $t->sends(admin => $owner, 'edit', { %saved, 'user.pending_email' => '', can_have_image => 1 }, 'an admin can add a picture but is not told the new address');
    $t->set_vars($owner, pending_email_expiry => time - 1);
    $t->sends(owner => $owner, 'edit', { 'user.pending_email' => '' }, 'one that ran out is forgotten');

    my $senior = $t->someone(senior => $t->member(experience => 5000, numwriteups => 50));
    $t->sends(senior => $senior, 'edit', { can_have_image => 1 }, 'a member of level 1 or more can have a picture');
};

subtest 'their settings, one by one' => sub {
    is($t->who_gets($owner, 'editvars', 'user_editvars'), 'admin', 'for admins only');
    for my $name (qw(guest member owner editor)) {
        my $got = $t->data($name => $owner, 'editvars');
        ok(!$got->{vars} && $got->{redirect} =~ /\b@{[ $Everything::CONF->permission_denied ]}\z/, "a $name gets Permission Denied") or diag explain $got;
    }
    my $page = $t->data(admin => $owner, 'editvars');
    $t->has($page, { target_user => { node_id => $owner, title => $t->title($owner) }, vars_count => scalar @{ $page->{vars} } }, 'whose they are');
    my %got = map { $_->{key} => $_->{value} } @{ $page->{vars} };
    is_deeply([ @got{qw(mission motto)} ], [ 'Soup', 'More soup' ], 'what each is set to');
    is_deeply([ map { $_->{key} } @{ $page->{vars} } ], [ sort keys %got ], 'in order');
};

$t->nobody_visited;
done_testing();
