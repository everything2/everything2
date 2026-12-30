#!/usr/bin/perl -w
# What the chatterbox does with dice, invitations, help, easter eggs and macros, typed the way a member does.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use TestRoute;
use TestSeed;

initEverything 'everything';
my ($DB, $APP) = ($Everything::DB, $Everything::APP);
my @seeded;
END { if ($DB) { $DB->sqlDelete('message', "author_user=$_ OR for_user=$_") for @seeded; TestSeed::cleanup($DB); } }

my $route  = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $member = TestSeed::make_user($DB, $APP, label => 'chatter', password => 'blah');
my $friend = TestSeed::make_user($DB, $APP, label => 'friend', GP => 10);
@seeded = map { $_->{node_id} } $member, $friend;
my ($me, $them) = @seeded;

my $settings = sub {
    my (%set) = @_;
    my $user = $DB->getNodeById($me, 'force');
    my $vars = Everything::Settings->of($user);
    @{$vars}{keys %set} = values %set;
    Everything::Settings->save($user, $vars);
    $DB->updateNode($user, -1);
    return;
};
my $type = sub { my ($text) = @_; return $route->post($member, '/api/chatter/create', { message => $text }) };
my $said = sub { return scalar $DB->sqlSelect('msgtext', 'message', "for_user=0 AND author_user=$me", 'ORDER BY message_id DESC LIMIT 1') };
my $told = sub { my ($id) = @_; return scalar $DB->sqlSelect('msgtext', 'message', "for_user=$id", 'ORDER BY message_id DESC LIMIT 1') };

for my $case (
    [ '/roll 3d1',        qr{^/rolls 3d1 &rarr; 3$},        'dice are added up' ],
    [ '/rolls 2d1+5',     qr{^/rolls 2d1\+5 &rarr; 7$},     '...with a number added' ],
    [ '/roll 2d1 - 5',    qr{^/rolls 2d1-5 &rarr; -3$},     '...or taken away' ],
    [ '/roll 4d1keep3',   qr{^/rolls 4d1keep3 &rarr; 3$},   '...or only some of them kept' ],
    [ '/roll 5d0',        qr{^/rolls 5d0 &rarr; 0$},        'dice with no sides come to nothing' ],
    [ '/roll 3d6',        qr{^/rolls 3d6 &rarr; (?:[3-9]|1[0-8])$}, 'three dice are 3 to 18' ],
    [ '/flip',            qr{^/rolls 1d2 &rarr; [12]$},     'a coin has two sides' ],
    [ '/roll 1001d6',     qr{makes a mess\.$},              'a thousand dice is the most' ],
    [ '/roll 1d-2',       qr{^/rolls anti-dice},            'dice have no negative sides' ],
    [ '/roll badly',      qr{^/rolls poorly, format},       'anything else is rolled poorly' ],
    [ '/me waves',        qr{^/me waves$},                  'an action goes up as typed' ],
    [ '/my hat',          qr{^/me's hat$},                  '/my is /me\'s' ],
    [ '/aria la la',      qr{^/sing la la$},                'an aria is sung' ],
) {
    my ($text, $expect, $label) = @$case;
    my $r = $type->($text);
    is($r->{success}, 1, "$text: posted") or diag explain $r;
    like($said->(), $expect, $label);
}

my $r = $type->('/aria la la');
is($r->{success}, 0, 'saying the same again soon is refused');
is($r->{error}, q|You just said that, so it wasn't posted again.|, '...and says why');
$type->('/roll 1d1');
like($type->('/roll 1d1')->{error}, qr/^That came up the same as last time/, 'dice that come up the same say so');

# A command with nothing after it says how it's used, and doesn't reach the room
my $last_said = $said->();
for my $case (
    [ '/roll',             '/roll 3d6' ],
    [ '/rolls',            '/roll 3d6' ],
    [ '/fireball',         '/fireball <user>' ],
    [ '/explode',          '/fireball <user>' ],
    [ '/sanctify',         '/sanctify <user>' ],
    [ '/msg',              '/msg <user> <text>' ],
    [ '/msg?',             '/msg <user> <text>' ],
    [ '/tell',             '/msg <user> <text>' ],
    [ '/MSG somebody',     '/msg <user> <text>' ],
    [ '/invite',           '/invite <user>' ],
    [ '/ignore',           '/ignore <user>' ],
    [ '/unignore',         '/unignore <user>' ],
    [ '/macro',            '/macro <name>' ],
    [ '/borg',             '/borg <user>' ],
    [ '/fakeborg',         '/fakeborg <name>' ],
    [ '/drag',             '/drag <user>' ],
    [ '/topic',            '/topic <text>' ],
    [ '/sayas',            '/sayas <user> <text>' ],
    [ '/sayas edb',        '/sayas <user> <text>' ],
) {
    my ($text, $usage) = @$case;
    my $answer = $type->($text);
    is($answer->{success}, 0, "$text: refused");
    like($answer->{error}, qr/^Nothing was posted\. Usage: \Q$usage\E/, '...with how to use it');
}
is($said->(), $last_said, 'none of them was said in the room');
is($type->('/sing')->{success}, 1, 'a song needs no words');

is($type->("/invite $friend->{title}")->{success}, 1, 'an invitation is sent');
is($told->($them), 'come join me outside', 'it says where to come');

$r = $type->('/help');
is_deeply([ @{$r}{qw(success poll_messages)} ], [ 1, 1 ], 'help is on its way');
ok(length($told->($me) // ''), 'as a private message');
like($type->("/help nothing $$")->{error}, qr/^Unknown help topic: nothing_$$\. Try/, 'unless there is none on that');

# Easter eggs
my $eggs = Everything::Settings->named('egg commands');
my ($word) = grep { !/s$/ && $eggs->{$_} =~ /\S/ } sort keys %$eggs;
SKIP: {
    skip 'no egg commands here', 9 unless $word;
    my $expect = $eggs->{$word} =~ /~/ ? $eggs->{$word} =~ s/~/$friend->{title}/gr : "$eggs->{$word} $friend->{title}";
    $settings->(easter_eggs => 0);
    like($type->("/$word $friend->{title}")->{error}, qr/out of easter eggs/, 'an egg takes an egg');
    $settings->(easter_eggs => 3);
    like($type->("/$word nobody-$$")->{error}, qr/^User "nobody-$$" not found/, '...and somebody to throw it at');
    like($type->("/$word $member->{title}")->{error}, qr/on yourself/, '...who is not you');
    is($type->("/$word $friend->{title}")->{success}, 1, 'then it is thrown');
    is($said->(), "/me $expect", '...and the room sees what it did');
    is($type->("/${word}s $friend->{title}")->{success}, 0, 'a plural is the same egg, so this is a repeat');
    my $fresh = $DB->getNodeById($me, 'force');
    is(Everything::Settings->of($fresh)->{easter_eggs}, 2, 'it cost one egg, and the repeat none');
    is($DB->getNodeById($them, 'force')->{GP}, 13, 'and gave them 3 GP');
    is($type->("/$word")->{error}, "Nothing was posted. Usage: /$word <user>", 'with nobody named it says how to throw it');
}

done_testing();
