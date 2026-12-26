#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 401_gifts_and_spending.t
#
# Members spending their own GP through the real app (#4953): sanctifying, the
# Wheel of Surprise, the penny jar and costumes. Each result is read back from
# the database, including what must not have moved.
#
# Every endpoint that spends takes the member's lock first, so two requests at
# once can't spend the same balance (t/271 sends real ones at once).
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Time::HiRes;
use Everything;
use WriteTest;

my $t = WriteTest->new('gift') or plan skip_all => 'app.psgi unavailable';
my ($DB, $APP) = ($t->DB, $t->APP);
my @high_level = (experience => 1_000_000, numwriteups => 1000);

subtest 'sanctifying' => sub {
    my $giver = $t->member(@high_level, GP => 25);
    my $newcomer = $t->member(GP => 25);
    my ($friend, $abstainer) = ($t->member(GP => 3, experience => 40, votesleft => 2), $t->member(vars => { GPoptout => 1 }));
    my $give = sub { my ($to, %o) = @_; return $t->post($giver, '/api/sanctify/give', { recipient => $to, %o }) };
    my %had = map { $_ => $t->balances($_) } $giver, $friend, $abstainer;

    $t->refused([ guest => undef, newcomer => $newcomer ], '/api/sanctify/give', { recipient => $t->title($friend) });
    like($give->('')->{error}, qr/specify a recipient/, 'someone has to be named');
    like($give->("nobody $$")->{error}, qr/not found/, '... who exists');
    like($give->('Guest User')->{error}, qr/not found/, '... and has an account');
    like($give->($t->title($giver))->{error}, qr/yourself/, '... of their own');
    like($give->($t->title($abstainer))->{error}, qr/opted out/, '... and wants GP');
    $t->moved($_, $had{$_}, {}, 'no refusal moved anything') for $giver, $friend, $abstainer;

    # Another web server has changed the recipient since this one last read them
    $DB->getNodeById($friend);
    $DB->sqlUpdate('user', { stars => 7, votesleft => 1 }, "user_id=$friend");
    my $r = $give->($t->title($friend));
    is($r->{success}, 1, 'a high-level member sanctifies someone') or diag($r->{error});
    $t->moved($giver, $had{$giver}, { GP => -10 }, 'it costs them 10 GP');
    $t->moved($friend, $had{$friend}, { GP => 10, sanctity => 1, votesleft => -1 }, 'the recipient gets those and a point of sanctity');
    is($t->field('stars', 'user', "user_id=$friend"), 7, '... and keeps what they were given elsewhere meanwhile');
    is($r->{newGP}, 15, 'the giver is told what they have left');
    is($t->messages($friend, '%sanctified% by [' . $t->title($giver) . ']!'), 1, 'and the recipient who it was');
    is($t->logged('%sanctified ' . $t->title($friend) . '%'), 1, '... which is logged');

    is($give->($t->title($friend), anonymous => 1)->{success}, 1, 'a second one, without a name');
    is($t->messages($friend, "Whoa! You've been [Sanctify|sanctified]!"), 1, '... leaves it out');
    like($give->($t->title($friend))->{error}, qr/at least 10 GP/, 'a third is more than they have');
    $t->moved($giver, $had{$giver}, { GP => -20 }, '... and costs nothing');
};

subtest 'the Wheel of Surprise' => sub {
    my $player = $t->member(GP => 50);
    my $poor = $t->member(GP => 4);
    my $abstainer = $t->member(GP => 50, vars => { GPoptout => 1 });
    $t->refused([ guest => undef, 'member with 4 GP' => $poor, 'member who opted out of GP' => $abstainer ], '/api/wheel/spin', {}, { status => 403 });
    is_deeply([ map { $t->balances($_)->{GP} } $poor, $abstainer ], [ 4, 50 ], 'which costs them nothing');

    my %prize = map { $_ => 0 } qw(cools tokens easter_eggs);
    for my $spin (1 .. 6) {
        my $gp = $t->balances($player)->{GP};
        my $r = $t->post($player, '/api/wheel/spin', {});
        my ($now, $vars) = ($t->balances($player)->{GP}, $t->vars($player));
        my %won = map { $_ => ($vars->{$_} || 0) - $prize{$_} } keys %prize;
        my $as_told = { nothing => $now == $gp - 5, refund => $now == $gp, gp => $now > $gp - 5,
            cool => $won{cools} > 0 && $now == $gp - 5, token => $won{tokens} == 1 && $now == $gp - 5, easter_egg => $won{easter_eggs} > 0 && $now == $gp - 5 };
        ok($r->{success} && $as_told->{ $r->{prizeType} }, "spin $spin: $r->{prizeType}, as saved") or diag(explain($r), "GP $gp -> $now");
        is($vars->{spin_wheel}, $spin, '... and counted');
        is($r->{user}{GP}, $now, '... with the GP they are shown');
        $prize{$_} += $won{$_} for keys %prize;
        last if $now < 5;
    }
};

subtest 'the penny jar' => sub {
    my ($member, $poor, $abstainer) = ($t->member(GP => 5), $t->member(GP => 0), $t->member(GP => 5, vars => { GPoptout => 1 }));
    $t->refused([ guest => undef, 'member who opted out of GP' => $abstainer ], "/api/e2_penny_jar/$_", {}) for qw(give take);
    $t->refused([ 'member with no GP' => $poor ], '/api/e2_penny_jar/give', {});
    is_deeply([ map { $t->balances($_)->{GP} } $poor, $abstainer ], [ 0, 5 ], 'nothing moved');

    my $given = $t->post($member, '/api/e2_penny_jar/give', {});
    is($given->{success}, 1, 'a member gives a penny');
    cmp_ok($given->{pennies_in_jar}, '>', 0, '... which is in the jar');
    is($t->balances($member)->{GP}, 4, '... and not theirs any more');
    is($t->post($member, '/api/e2_penny_jar/take', {})->{success}, 1, 'and takes one');
    is($t->balances($member)->{GP}, 5, '... which is');
};

subtest 'costumes' => sub {
    my ($member, $poor) = ($t->member(GP => 40), $t->member(GP => 29));
    my $buy = sub { my ($who, $what) = @_; return $t->post($who, '/api/costumes/buy', { costume => $what }) };
    no warnings 'redefine';
    {
        local *Everything::Application::inHalloweenPeriod = sub { 0 };
        like($buy->($member, 'A Ghost')->{error}, qr/closed/, 'the shop is closed for most of the year');
    }
    local *Everything::Application::inHalloweenPeriod = sub { 1 };
    $t->refused([ guest => undef, 'member with 29 GP' => $poor ], '/api/costumes/buy', { costume => 'A Ghost' });
    like($buy->($member, '[<>]')->{error}, qr/enter a costume/, 'a costume needs a name');
    like($buy->($member, 'x' x 41)->{error}, qr/too long/, '... of 40 characters at most');
    like($buy->($member, $t->title($poor))->{error}, qr/also a username/, "... that isn't somebody else's");
    is($t->balances($member)->{GP}, 40, 'none of which cost anything');
    is($buy->($member, "[A Ghost $$]")->{success}, 1, 'a member dresses up');
    is($t->vars($member)->{costume}, "A Ghost $$", '... which is saved, without brackets');
    is($t->balances($member)->{GP}, 10, '... for 30 GP');

    my $undress = { username => $t->title($member) };
    $t->refused([ guest => undef, member => $poor, chanop => $t->chanop ], '/api/costumes/remove', $undress);
    is($t->vars($member)->{costume}, "A Ghost $$", 'only the staff can take it off');
    is($t->post($t->editor, '/api/costumes/remove', $undress)->{success}, 1, 'an editor does');
    ok(!exists $t->vars($member)->{costume}, '... for good');
    is($t->balances($member)->{GP}, 10, '... without a refund');
    is($t->messages($member, '%costume has been removed%'), 1, '... and they are told');
    like($t->post($t->editor, '/api/costumes/remove', $undress)->{error}, qr/not wearing/, "there's nothing to take off twice");
};

subtest 'one request that spends at a time' => sub {
    my $member = $t->member(@high_level, GP => 1000);    # some of these requests buy something
    my $friend = $t->member();
    my $lock = "e2_spend_$member";

    # Looked at from inside the request, just as the endpoint is about to run
    my $held;
    my $refresh = \&Everything::API::refresh_request_user;
    no warnings 'redefine';
    local *Everything::API::refresh_request_user = sub {
        $held = $DB->{dbh}->selectrow_array('SELECT IS_USED_LOCK(?) = CONNECTION_ID()', undef, $lock);
        return $refresh->(@_);
    };
    my @spends = (
        (map { "/api/giftshop/$_" } qw(star buyvotes givevotes giveching buyching buytoken settopic buyeggs giveegg)),
        qw(/api/sanctify/give /api/wheel/spin /api/e2_penny_jar/give /api/e2_penny_jar/take /api/costumes/buy /api/xp/recalculate
           /api/bounties /api/bounties/remove /api/cool/writeup/1 /api/vote/writeup/1 /api/chatter/create));
    for my $path (@spends) {
        $held = undef;
        $t->post($member, $path, {});
        ok($held, "$path runs with the member's lock");
        is($DB->{dbh}->selectrow_array('SELECT IS_FREE_LOCK(?)', undef, $lock), 1, '... and lets go of it');
    }
    $held = undef;
    $t->post($member, '/api/giftshop/status', {});
    ok(!$held, "looking at the shop doesn't need it");

    # Another request has the lock until its connection goes away, a second from now
    my $gp = $t->balances($member)->{GP};
    my $other = $DB->{dbh}->clone({ RaiseError => 1, PrintError => 0 });
    $other->do('SET SESSION wait_timeout = 1');
    is($other->selectrow_array('SELECT GET_LOCK(?, 0)', undef, $lock), 1, 'another request is spending');
    my $start = Time::HiRes::time();
    my $r = $t->post($member, '/api/sanctify/give', { recipient => $t->title($friend) });
    cmp_ok(Time::HiRes::time() - $start, '>', 0.5, 'the next one waits for it');
    is($r->{success}, 1, '... and then goes through') or diag($r->{error});
    is($t->balances($member)->{GP}, $gp - 10, '... once');
    eval { $other->disconnect };
};

$t->nobody_visited;
done_testing();
