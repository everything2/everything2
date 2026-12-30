#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 302_sanctify_fireball.t
#
# The chatterbox /sanctify and /fireball (POST /api/chatter/create, through
# app.psgi) follow the old rules.
#
# /sanctify is the Sanctify page from the chatterbox: the same rules (level 11
# or an editor, 10 GP, neither opted out of GP, not yourself), the giver's 10 GP
# go to the recipient with a point of sanctity, Cool Man Eddie tells them it
# happened in the catbox, it's in the security log, and the room sees it.
#
# /fireball (level 15, one easter egg) gives 5 GP and a point of sanctity, sends
# the WHOOSH message and posts one of the fire verbs. With no egg it fizzles in
# public and gives nothing.
#
# Neither touches the recipient's last-seen time.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::SecurityLog qw(:events);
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

my $APP = $Everything::APP;
my $long_ago = '2020-01-02 03:04:05';

# Level 15 (12000 XP, 75 writeups), level 12, and level 0
my $giver   = TestSeed::make_user($DB, $APP, label => 'sf-g', password => 'blah', GP => 100, experience => 13000, numwriteups => 80, online => 1);
my $middle  = TestSeed::make_user($DB, $APP, label => 'sf-m', password => 'blah', GP => 100, experience => 8000,  numwriteups => 60, online => 1);
my $newbie  = TestSeed::make_user($DB, $APP, label => 'sf-n', password => 'blah', GP => 100, online => 1);
my $target  = TestSeed::make_user($DB, $APP, label => 'sf-t', GP => 0, lasttime => $long_ago);
my $optout  = TestSeed::make_user($DB, $APP, label => 'sf-o', GP => 0);
{
    my $v = Everything::Settings->of($optout);
    $v->{GPoptout} = 1;
    Everything::Settings->save($optout, $v);
}
my $eddie = $DB->getNode('Cool Man Eddie', 'user');
my $max_seclog = int($DB->sqlSelect('MAX(seclog_id)', 'seclog') || 0);

END {
    if ($DB) {
        $DB->sqlDelete('seclog', "seclog_id > $max_seclog AND seclog_event=" . SECLOG_SANCTIFY
            . " AND seclog_user IN ($giver->{node_id}, $middle->{node_id}, $newbie->{node_id})");
        TestSeed::cleanup($DB);
    }
}

is($APP->get_blessed_node($DB->getNodeById($giver->{node_id}, 'force'))->level, 15, 'the giver is level 15');
is($APP->get_blessed_node($DB->getNodeById($middle->{node_id}, 'force'))->level, 12, 'the middle member is level 12');

my $request = sub {
    my ($user, $path, $body) = @_;
    my $u = $DB->getNodeById($user->{node_id}, 'force');
    my $res = $test->request(HTTP::Request::Common::POST($path,
        Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}"),
        'Content-Type' => 'application/json', Content => encode_json($body)));
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
};
my $chat = sub { my ($user, $text) = @_; return $request->($user, '/api/chatter/create', { message => $text }) };

my $row  = sub { my ($u) = @_; return $DB->sqlSelectHashref('GP, lasttime', 'user', "user_id=$u->{node_id}") };
my $gp   = sub { return int($row->(@_)->{GP} || 0) };
my $sanctity = sub { my ($u) = @_; return int($DB->getNodeById($u->{node_id}, 'force')->{sanctity} || 0) };
my $eggs = sub { my ($u) = @_; return int(Everything::Settings->of($DB->getNodeById($u->{node_id}, 'force'))->{easter_eggs} || 0) };
my $set_eggs = sub {
    my ($u, $n) = @_;
    my $fresh = $DB->getNodeById($u->{node_id}, 'force');
    my $v = Everything::Settings->of($fresh);
    $v->{easter_eggs} = $n;
    Everything::Settings->save($fresh, $v);
};
my $private_to = sub {
    my ($u, $like) = @_;
    return $DB->sqlSelect('msgtext', 'message', "for_user=$u->{node_id} AND msgtext LIKE " . $DB->quote($like)
        . ' ORDER BY message_id DESC LIMIT 1');
};
my $last_post = sub {
    my ($u) = @_;
    return $DB->sqlSelect('msgtext', 'message', "for_user=0 AND author_user=$u->{node_id} ORDER BY message_id DESC LIMIT 1") // '';
};
my $logged = sub {
    my ($u) = @_;
    return $DB->sqlSelect('seclog_details', 'seclog', "seclog_id > $max_seclog AND seclog_event=" . SECLOG_SANCTIFY
        . " AND seclog_user=$u->{node_id} ORDER BY seclog_id DESC LIMIT 1") // '';
};

subtest '/sanctify gives 10 GP and a point of sanctity, as the Sanctify page does' => sub {
    my $r = $chat->($middle, "/sanctify $target->{title}");
    ok($r->{success}, 'a level 12 member sanctifies someone from the chatterbox') or diag explain $r;
    is($gp->($target), 10, 'the recipient gains 10 GP');
    is($gp->($middle), 90, "... from the giver's own GP");
    is($sanctity->($target), 1, '... and a point of sanctity');
    is($private_to->($target, '%sanctified%'), "Whoa! You've been [Sanctify|sanctified] in the catbox by [$middle->{title}]!",
        'Cool Man Eddie tells them');
    is($logged->($middle), "$middle->{title} sanctified $target->{title} with 10 GP in the chatterbox.", "it's in the security log");
    is($last_post->($middle), "/sanctify $target->{title}", 'the room sees it');
    is($row->($target)->{lasttime}, $long_ago, "the recipient's last-seen time is untouched");
};

subtest '/sanctify keeps the Sanctify page rules' => sub {
    my $r = $chat->($newbie, "/sanctify $target->{title}");
    ok(!$r->{success}, 'a new member may not sanctify');
    like($r->{error} // '', qr/Level 11/, '... and is told the level');

    $r = $chat->($middle, "/sanctify $optout->{title}");
    ok(!$r->{success}, 'nobody may sanctify a member who opted out of GP');
    like($r->{error} // '', qr/opted out/, '... and is told why');

    $r = $chat->($middle, "/sanctify $middle->{title}");
    ok(!$r->{success}, 'nobody may sanctify themselves');

    $r = $chat->($middle, '/sanctify Guest User');
    ok(!$r->{success}, 'nor the Guest User account');

    is($gp->($target), 10, 'no GP moved');
    is($gp->($optout), 0, '... to anyone');
    is($gp->($middle), 90, '... or from the giver');
};

subtest 'the Sanctify page still works' => sub {
    my $r = $request->($middle, '/api/sanctify/give', { recipient => $target->{title}, anonymous => 1 });
    ok($r->{success}, 'an anonymous sanctify from the page') or diag explain $r;
    is($r->{newGP}, 80, "it reports the giver's new GP");
    is($r->{recipientSanctity}, 2, "... and the recipient's sanctity");
    is($gp->($target), 20, 'the recipient gains 10 GP');
    is($private_to->($target, '%sanctified%'), "Whoa! You've been [Sanctify|sanctified]!", "Eddie's message leaves the giver out");
    is($logged->($middle), "$middle->{title} sanctified $target->{title} with 10 GP.", "it's in the security log");
};

subtest '/fireball spends an egg on 5 GP, a point of sanctity and the WHOOSH message' => sub {
    $set_eggs->($giver, 1);
    my $r = $chat->($giver, "/fireball $target->{title}");
    ok($r->{success}, 'a level 15 member fireballs someone') or diag explain $r;
    is($eggs->($giver), 0, 'using up their egg');
    is($gp->($target), 25, 'the recipient gains 5 GP');
    is($gp->($giver), 100, "... which doesn't come from the giver");
    is($sanctity->($target), 3, '... and a point of sanctity');
    like($private_to->($target, 'WHOOSH!%') // '', qr/^WHOOSH! You feel yourself engulfed in flames!.*\[5 GP\|love\].*user \[\Q$giver->{title}\E\]\.$/,
        'they get the WHOOSH message');
    like($last_post->($giver), qr{^/(fireball|conflagrate|immolate|singe|explode|limn) \Q$target->{title}\E$}, 'the room sees the fire');
    is($row->($target)->{lasttime}, $long_ago, "the recipient's last-seen time is untouched");
};

subtest '/fireball with no egg fizzles' => sub {
    my $r = $chat->($giver, "/fireball $target->{title}");
    ok($r->{success}, 'the fireball is posted');
    is($last_post->($giver), "/me's fireball fizzles.", '... and fizzles');
    is($gp->($target), 25, 'giving no GP');
    is($sanctity->($target), 3, '... or sanctity');
};

subtest '/fireball does not reach the Guest User account' => sub {
    $set_eggs->($giver, 1);
    my $r = $chat->($giver, '/fireball Guest User');
    ok(!$r->{success}, 'the fireball is refused');
    is($eggs->($giver), 1, '... and keeps the egg');
    $set_eggs->($giver, 0);
};

subtest '/fireball needs level 15' => sub {
    $set_eggs->($middle, 1);
    my $r = $chat->($middle, "/fireball $target->{title}");
    ok(!$r->{success}, 'a level 12 member may not fireball');
    like($r->{error} // '', qr/level 15/, '... and is told the level');
    is($eggs->($middle), 1, '... and keeps the egg');
    is($gp->($target), 25, '... giving no GP');
};

done_testing();
