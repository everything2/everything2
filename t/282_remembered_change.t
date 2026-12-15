#!/usr/bin/perl -w

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;

initEverything('development-docker');

# The "You gained" XP/GP numbers on a member (#4883). Everything here is in memory:
# nothing is saved, so the member's stored vars and numbers are left alone.

my $user = $APP->node_by_name('normaluser3', 'user');
ok($user, 'a member to check') or BAIL_OUT('no normaluser3');

my $data = $user->NODEDATA;
my %saved = (experience => $data->{experience}, GP => $data->{GP});
my %saved_vars = map { $_ => $user->VARS->{$_} } qw(oldexp oldGP);

# A remembered 0 is stored as a blank and comes back as ""
$data->{experience} = 2;
$data->{GP} = 1;
$user->VARS->{oldexp} = '';
$user->VARS->{oldGP} = '';
is($user->newxp(1), 2, 'newxp: going up from a remembered 0 is a gain');
is($user->VARS->{oldexp}, '', 'newxp: keep leaves the remembered value');
is($user->newgp(1), 1, 'newgp: going up from a remembered 0 is a gain');
is($user->newxp, 2, 'newxp: reports the gain and remembers');
is($user->VARS->{oldexp}, 2, 'newxp: remembers the current XP');
is($user->newxp, 0, 'newxp: no change next time');

# Never remembered: no gain, now remembered
delete $user->VARS->{oldexp};
delete $user->VARS->{oldGP};
$data->{experience} = 900;
$data->{GP} = 40;
is($user->newxp, 0, 'newxp: nothing remembered is not a gain');
is($user->VARS->{oldexp}, 900, 'newxp: and the current XP is remembered');
is($user->newgp, 0, 'newgp: nothing remembered is not a gain');
is($user->VARS->{oldGP}, 40, 'newgp: and the current GP is remembered');

# Going down: XP reports it, GP doesn't
$data->{experience} = 890;
$data->{GP} = 30;
is($user->newxp, -10, 'newxp: a drop is reported as negative');
is($user->newgp, 0, 'newgp: a drop is not reported');
is($user->VARS->{oldGP}, 30, 'newgp: but the remembered GP follows it');

# Put the in-memory copy back
$data->{$_} = $saved{$_} for keys %saved;
for (keys %saved_vars) {
    if (defined $saved_vars{$_}) { $user->VARS->{$_} = $saved_vars{$_} } else { delete $user->VARS->{$_} }
}

done_testing();
