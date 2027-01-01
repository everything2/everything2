#!/usr/bin/perl
#
# api-routes.pl -- every API address, the methods it answers and the handler for each.
#
#   perl tools/api-routes.pl                 # a table
#   perl tools/api-routes.pl --json          # what tests/fixtures/api-routes.json holds (t/526 says when it's out of date)
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use JSON ();
use Everything;
use Everything::APIRouter;

initEverything 'everything';

my $api = Everything::APIRouter->new->CONTROLLER_TABLE;
my @routes = map { my $name = $_; map { { module => $name, method => $_->[0], path => $_->[1], handler => $_->[2] } } @{ $api->{$name}->route_table } } sort keys %$api;

if (grep { $_ eq '--json' } @ARGV) {
  my %methods;
  push @{ $methods{"/api/$_->{module}" . (length $_->{path} ? "/$_->{path}" : '')} }, $_->{method} foreach @routes;
  print "{\n", join(",\n", map { '  ' . JSON->new->allow_nonref->encode($_) . ': "' . join(' ', @{ $methods{$_} }) . '"' } sort keys %methods), "\n}\n";
} else {
  printf "%-6s /api/%-60s %s\n", $_->{method}, $_->{module} . (length $_->{path} ? "/$_->{path}" : ''), $_->{handler} foreach @routes;
}
