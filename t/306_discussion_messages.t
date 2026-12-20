#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 306_discussion_messages.t
#
# Virgil's private messages about usergroup discussions, sent through the real
# discussions API (#4935):
#
#   - "announce" on a new discussion messages every member of the group;
#     without it, nobody is messaged;
#   - a reply messages the author of the comment replied to, unless that is
#     the replier, or the author turned off discussion reply messages
#     (no_discussionreplynotify).
#
# Messages are shown through the link parser, not as HTML, so the links are E2
# link syntax: the person as [name[user]], the discussion as [text|title[debate]].
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $APP    = $Everything::APP;
my $root   = $DB->getNode('root', 'user');
my $virgil = $DB->getNode('Virgil', 'user');
ok($virgil, 'Virgil exists');

my %u = map { $_ => TestSeed::make_user($DB, $APP, label => "dm-$_", password => 'blah') } qw(starter member quiet);
ok($u{starter} && $u{member} && $u{quiet}, 'three members');
my $outsider = TestSeed::make_user($DB, $APP, label => 'dm-out');

my $stamp = "Discussion messages $$ " . time();
my $group = $DB->insertNode("$stamp group", 'usergroup', $root, {}, 1);
$DB->insertIntoNodegroup($DB->getNodeById($group, 'force'), -1, $u{$_}) for qw(starter member quiet);

my @made;
END {
    if ($DB) {
        for my $id (reverse(@made), $group) {
            next unless $id;
            my $n = $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        TestSeed::cleanup($DB);
    }
}

my %cookie = map {
    my $n = $DB->getNodeById($u{$_}{node_id}, 'force');
    ($_ => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$n->{title}|$n->{passwd}"));
} keys %u;

sub api {
    my ($who, $path, $data) = @_;
    my $res = $test->request(HTTP::Request::Common::POST($path, Cookie => $cookie{$who},
        'Content-Type' => 'application/json', Content => encode_json($data // {})));
    return decode_json($res->content);
}

# Virgil's messages to a user, newest last
sub from_virgil {
    my ($user) = @_;
    return $DB->{dbh}->selectall_arrayref(
        'SELECT msgtext, for_usergroup FROM message WHERE for_user=? AND author_user=? ORDER BY message_id',
        { Slice => {} }, $user->{node_id}, $virgil->{node_id});
}

my $disc;

subtest 'announcing a new discussion messages the group' => sub {
    my $r = api('starter', '/api/debatecomments/action/create',
        { title => "$stamp topic", restricted => $group, doctext => '<p>Thoughts?</p>', announce => 1 });
    is($r->{success}, 1, 'the discussion is created');
    $disc = $r->{node_id};
    push @made, $disc;

    my $text = "Make it known, [$u{starter}{title}\[user]] just started a new discussion: [$stamp group: $stamp topic|$stamp topic\[debate]].";
    for my $who (qw(starter member quiet)) {
        my $got = from_virgil($u{$who});
        is(scalar @$got, 1, "$who has one message from Virgil");
        is($got->[0]{msgtext}, $text, '... announcing the discussion');
        is($got->[0]{for_usergroup}, $group, '... sent to the group');
    }
    is(scalar @{ from_virgil($outsider) }, 0, 'someone outside the group gets nothing');
};

subtest 'without announce, nobody is messaged' => sub {
    my $r = api('starter', '/api/debatecomments/action/create',
        { title => "$stamp quiet topic", restricted => $group, doctext => '<p>Shh.</p>', announce => 0 });
    is($r->{success}, 1, 'the discussion is created');
    push @made, $r->{node_id};
    is(scalar @{ from_virgil($u{$_}) }, 1, "$_ still has just the announcement") for qw(starter member quiet);
};

my $reply;

subtest 'a reply messages the author of the comment replied to' => sub {
    my $r = api('member', "/api/debatecomments/$disc/action/reply", { title => "re: $stamp topic", doctext => '<p>Mine.</p>' });
    is($r->{success}, 1, 'member replies');
    $reply = $r->{node_id};
    push @made, $reply;

    my $got = from_virgil($u{starter});
    is(scalar @$got, 2, 'the starter has a second message from Virgil');
    is($got->[-1]{msgtext}, "Attention, [$u{member}{title}\[user]] just replied to [$stamp topic|$stamp topic\[debate]].",
        '... naming the replier and linking the discussion');
    is($got->[-1]{for_usergroup}, 0, '... sent to them alone');
    is(scalar @{ from_virgil($u{member}) }, 1, 'the replier gets nothing new');
    is(scalar @{ from_virgil($u{quiet}) }, 1, 'nor does anyone else in the group');
};

subtest 'replying to your own comment sends nothing' => sub {
    my $r = api('starter', "/api/debatecomments/$disc/action/reply", { title => "re: $stamp topic (me)", doctext => '<p>And me.</p>' });
    is($r->{success}, 1, 'the starter replies to their own discussion');
    push @made, $r->{node_id};
    is(scalar @{ from_virgil($u{starter}) }, 2, 'the starter gets no message about it');
};

subtest 'an author who turned the messages off gets none' => sub {
    my $p = api('quiet', '/api/preferences/set', { no_discussionreplynotify => 1 });
    is($p->{no_discussionreplynotify}, 1, 'quiet turns off discussion reply messages');

    my $q = api('quiet', "/api/debatecomments/$disc/action/reply", { title => "re: $stamp topic (quiet)", doctext => '<p>Hm.</p>' });
    is($q->{success}, 1, 'quiet comments');
    push @made, $q->{node_id};

    my $r = api('member', "/api/debatecomments/$q->{node_id}/action/reply", { title => "re: re: $stamp topic", doctext => '<p>Yes?</p>' });
    is($r->{success}, 1, 'member replies to quiet\'s comment');
    push @made, $r->{node_id};
    is(scalar @{ from_virgil($u{quiet}) }, 1, 'quiet has only the announcement');
    is(scalar @{ from_virgil($u{starter}) }, 3, 'while quiet\'s own comment still messaged the starter');
};

subtest 'brackets and pipes in titles don\'t break the link' => sub {
    my $r = api('member', '/api/debatecomments/action/create',
        { title => "$stamp [odd|title]", restricted => $group, doctext => '<p>x</p>', announce => 1 });
    is($r->{success}, 1, 'a discussion with brackets in its title');
    push @made, $r->{node_id};
    is(from_virgil($u{starter})->[-1]{msgtext},
        "Make it known, [$u{member}{title}\[user]] just started a new discussion: [$stamp group: $stamp oddtitle|$stamp oddtitle\[debate]].",
        'the link text and target leave them out');
};

done_testing();
