#!/usr/bin/perl -w

use strict;
use lib qw(/var/everything/ecore);
use lib qw(/var/libraries/lib/perl5);
use Everything;
initEverything 'everything';

print "Starting room refresh\n";
my $actions = Everything::Node::room->refresh_members;
foreach my $action (@$actions)
{
  print "action - $action->{action}, room - $action->{room}, user - $action->{user}\n";
}
print "Finished room refresh\n";
