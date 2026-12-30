#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 298_chatter_typos.t
#
# The chatterbox keeps private messages out of the room. /msg? and /tell? (online-only
# messages) are delivered privately; a mistyped /msg ("/mgs bob ...", "msg bob ...")
# and an unknown /command are held back with a note instead of being posted, as the
# old chatterbox did; members who set noTypoCheck get them posted as typed. Requests go
# through the app (app.psgi), as a signed-in member would make them.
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

my $APP = $Everything::APP;

my $me     = TestSeed::make_user($DB, $APP, label => 'typo', password => 'pw', online => 1);
my $friend = TestSeed::make_user($DB, $APP, label => 'typo-f', online => 1);
ok($me && $friend, 'a member and a friend, both online');
my ($uid, $fid) = ($me->{node_id}, $friend->{node_id});
$DB->sqlUpdate('user', { in_room => 0 }, "user_id=$uid");
my $n = 0;    # keeps every line unique (the room drops repeats)

my $say = sub {
    my ($text) = @_;
    my $u = $DB->getNodeById($uid, 'force');
    my $res = $test->request(HTTP::Request::Common::POST('/api/chatter/create',
        Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}"),
        'Content-Type' => 'application/json', Content => encode_json({ message => $text })));
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
};
my $in_room = sub {
    my ($like) = @_;
    return $DB->sqlSelect('COUNT(*)', 'message', "for_user=0 AND author_user=$uid AND msgtext LIKE " . $DB->quote("%$like%"));
};
my $to_friend = sub {
    my ($like) = @_;
    return $DB->sqlSelect('COUNT(*)', 'message', "for_user=$fid AND author_user=$uid AND msgtext LIKE " . $DB->quote("%$like%"));
};
my $set_typo_check_off = sub {
    my ($off) = @_;
    my $node = $DB->getNodeById($uid, 'force');
    my $v = Everything::Settings->of($node);
    if ($off) { $v->{noTypoCheck} = 1 } else { delete $v->{noTypoCheck} }
    Everything::Settings->save($node, $v);
};

subtest '/msg? and /tell? are delivered privately' => sub {
    for my $cmd ('/msg?', '/tell?') {
        my $secret = "online only " . ++$n . " $$";
        my $res = $say->("$cmd $friend->{title} $secret");
        is($res->{success}, 1, "$cmd is sent");
        is($to_friend->($secret), 1, 'the friend gets it');
        is($in_room->($secret), 0, 'and the room does not');
    }
};

subtest 'a mistyped /msg is held back' => sub {
    for my $typo ('/mgs', '/smg', 'msg', '/nsg', '/msh', '.msg') {
        my $secret = "my phone number " . ++$n . " $$";
        my $res = $say->("$typo $friend->{title} $secret");
        is($res->{success}, 0, "'$typo ...' is not posted");
        like($res->{error}, qr{mistyped /msg}, 'and the member is told why');
        is($in_room->($secret), 0, 'nothing reached the room');
        is($to_friend->($secret), 0, 'or the friend');
    }
};

subtest 'an unknown /command is held back' => sub {
    for my $line ("/frobnicate the widget " . ++$n, '/frobnicate') {
        my $res = $say->($line);
        is($res->{success}, 0, "'$line' is not posted");
        like($res->{error}, qr{"/frobnicate" isn't a chat command}, 'and the member is told why');
        is($in_room->('/frobnicate'), 0, 'nothing reached the room');
    }
};

subtest 'ordinary chatter and real commands still post' => sub {
    for my $line ("Meg says hello " . ++$n, "mug of cocoa " . ++$n, "/me waves " . ++$n,
                  "/whisper psst " . ++$n, '/sing', "message boards are fun " . ++$n) {
        my $res = $say->($line);
        is($res->{success}, 1, "'$line' posts");
        is($in_room->($line), 1, 'and is in the room');
    }
};

subtest 'with noTypoCheck set, lines post as typed' => sub {
    $set_typo_check_off->(1);
    my $typo = "/mgs to all " . ++$n;
    is($say->($typo)->{success}, 1, 'a mistyped /msg posts');
    is($in_room->($typo), 1, 'to the room');
    my $unknown = "/frobnicate loudly " . ++$n;
    is($say->($unknown)->{success}, 1, 'an unknown /command posts');
    is($in_room->($unknown), 1, 'to the room');
    $set_typo_check_off->(0);
};

$DB->sqlDelete('message', "author_user=$uid OR for_user=$uid");
TestSeed::cleanup($DB);

done_testing();
