#!/usr/bin/perl -w

use strict;
use lib qw(/var/libraries/lib/perl5);
use lib qw(/var/everything/ecore);
use Everything;
use Everything::Merit;
initEverything 'everything';

print "Starting IQM recalculation\n";
my $changed = Everything::Merit->recalculate;
print "Finished IQM recalculation: $changed changed\n";
