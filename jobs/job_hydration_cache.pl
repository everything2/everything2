#!/usr/bin/env perl
#
# job_hydration_cache.pl: the core nodes every web worker has in memory from its start (#4423),
# hydration/hydration_cache.json, made from this database.
#
#   perl jobs/job_hydration_cache.pl                 # uploads it, for ops/hydration-refresh.rb to fetch
#   perl jobs/job_hydration_cache.pl --output FILE   # writes it there instead
#
# In it are the nodes of the types in CONF->static_cache, which only change with a deploy, and Guest User.
# A core node that isn't in it comes from the database as any other does; one that changes while the site
# runs must never be, as the workers don't ask whether these are current.
#
use strict;
use warnings;
use lib qw(/var/libraries/lib/perl5);
use lib qw(/var/everything/ecore);
use Everything;
use Everything::AWS;
use Getopt::Long;
use JSON;

my $BUCKET = 'nodepack.everything2.com';
my $KEY    = 'hydration/hydration_cache.json';

GetOptions('output=s' => \my $output) or die "usage: $0 [--output FILE]\n";
initEverything 'everything';

# These change while the site runs, so they stay out whatever static_cache says (#4446)
my %never = map { $_ => 1 } qw(datastash room);

my (%node, %per_type);
foreach my $typename (grep { !$never{$_} } sort keys %{ $Everything::CONF->static_cache })
{
  my $type = getNode($typename, 'nodetype') or do { print STDERR "WARN: there is no type '$typename'\n"; next };
  my $ids = $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM node WHERE type_nodetype=?', undef, $type->{node_id});
  add($_) foreach @$ids;
}
add($Everything::CONF->guest_user);

# By node_id, so that two of them can be compared
my $json = JSON->new->canonical->pretty->utf8->encode([ map { $node{$_} } sort { $a <=> $b } keys %node ]);

print scalar(keys %node) . " nodes\n";
printf "  %-22s %d\n", $_, $per_type{$_} foreach sort { $per_type{$b} <=> $per_type{$a} || $a cmp $b } keys %per_type;

if (defined $output)
{
  open my $out, '>:raw', $output or die "$output: $!\n";
  print {$out} $json;
  close $out or die "$output: $!\n";
  print "Wrote $output\n";
}
else
{
  Everything::AWS->put_object($BUCKET, $KEY, $json);
  print "Uploaded $KEY\n";
}

sub add
{
  my ($node_id) = @_;
  return if $node{$node_id};
  my $node = hydrate($node_id) or return;
  $node{$node_id} = $node;
  $per_type{ $node->{type_title} // '(unknown)' }++;
  return;
}

# Produce a JSON-safe, fully-hydrated representation of a node: every MTI-joined
# scalar field, with the circular {type} hashref flattened to a type_title marker
# (CLAUDE.md: never ship $node->{type} -- it's a circular node hashref). Any other
# ref-valued field is dropped defensively; the static_cache types are scalar-field
# nodes, so nothing meaningful is lost (revisit if a bundled type needs a ref field).
sub hydrate
{
  my ($node_id) = @_;

  my $node = getNodeById($node_id);
  return unless $node;

  # For nodetypes, serialize the FULLY-DERIVED form. getNodeById can hand back a
  # nodetype whose inheritance is not resolved yet (resolvedInheritance unset, or set
  # with an empty sqltablelist); committing that half-derived state fooled getType's
  # "already resolved" guard at load and left constructNode building nodes without
  # their type-table columns (#4443/#4444). getType() forces full derivation, so the
  # committed sqltablelist/resolvedInheritance are consistent. (The derived tableArray
  # is an arrayref and is dropped below with the other refs; the loader rebuilds it
  # from sqltablelist.) #4446.
  if (($node->{type_nodetype} // 0) == 1)
  {
    my $derived = $DB->getType($node_id);
    $node = $derived if $derived;
  }

  my %flat = %$node;
  my $type = delete $flat{type};
  $flat{type_title} = $type ? $type->{title} : undef;

  foreach my $k (keys %flat)
  {
    delete $flat{$k} if ref $flat{$k};
  }

  # Sanitize: never source-control auth secrets. Guest User carries a password
  # hash, password salt, and a session validation token; blank any such field
  # (on every node, defensively) so the committed bundle stays structurally
  # faithful without shipping credentials. These are never needed for the cached
  # core nodes (a guest never authenticates).
  foreach my $secret (qw(passwd salt user_salt validationkey))
  {
    $flat{$secret} = '' if exists $flat{$secret};
  }

  # Int-ify the identity fields so the committed artifact is clean + canonical
  # (MySQL hands these back as strings). Other fields stay as-is.
  $flat{node_id}       = int($flat{node_id})       if defined $flat{node_id};
  $flat{type_nodetype} = int($flat{type_nodetype}) if defined $flat{type_nodetype};

  return \%flat;
}
