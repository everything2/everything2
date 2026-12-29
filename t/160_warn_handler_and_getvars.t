#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (RegularExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 160_warn_handler_and_getvars.t
#
# Uninitialized-value warnings:
#
#  1. "use diagnostics" anywhere in the app turns warnings on for every library, and
#     the ones Starman has inside it were reported as ours.
#
#  2. Application::getVars -- its "vars field does not exist" diagnostic used to
#     concatenate an undef getId() (warning in its own right when called on an
#     incomplete node). It now guards the id, so getVars on a vars-less node
#     returns {} without itself emitting an uninitialized-value warning.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::Application;

initEverything('development-docker');
my $APP = $Everything::APP;
ok($APP, 'Application object created');

#############################################################################
# 1. Modules the app gets by without
#############################################################################
ok( !$INC{"$_.pm"}, "$_ isn't loaded" ) for qw(diagnostics DateTime Devel/Caller);

#############################################################################
# 2. getVars on an incomplete node: returns {} and emits no uninitialized warning
#############################################################################
{
    my @warns;
    local $SIG{__WARN__} = sub { push @warns, $_[0] };

    # A bare hashref with neither node_id nor vars -- exercises the guarded
    # diagnostic path. Should not die and should not warn "uninitialized".
    my $vars = $APP->getVars({});
    is_deeply( $vars, {}, 'getVars on a vars-less node returns an empty hashref' );

    my @uninit = grep { /uninitialized value/ } @warns;
    is( scalar(@uninit), 0, 'getVars on an incomplete node emits no uninitialized-value warning' )
        or diag("unexpected: @uninit");
}

done_testing();
