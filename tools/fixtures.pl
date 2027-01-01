#!/usr/bin/perl

=head1 NAME

fixtures.pl - the nodes every dev database starts with

=head1 SYNOPSIS

  fixtures.pl load                  put db/fixtures into a new database (the tables are made first: db/schema)
  fixtures.pl show NODE_ID ...      print nodes the way the files hold them, to add one or bring one up to date

  --database NAME   the database (everything)
  --host, --user, --password
  --dir PATH        the fixtures (../db/fixtures from here)

=head1 DESCRIPTION

They have production's node ids, because so much code names a node by its id.

F<db/fixtures/nodes/E<lt>nodetypeE<gt>.json> is a list of nodes by node_id: their columns in C<node>, and
an object for each other table they have a row in. A column left out has its default. The type is the file's
name, and the key of the other tables (C<document_id>) is the node_id. C<vars> in C<setting> is an object of settings.

F<db/fixtures/links.json>, F<nodegroup.json> and F<nodeparam.json> are the rows of those tables.

=cut

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use DBI;
use File::Basename;
use Getopt::Long;
use JSON;
use Pod::Usage;
use Everything::Settings;

my %option = (database => 'everything', host => '', user => 'root', password => '', dir => "$FindBin::Bin/../db/fixtures");
GetOptions(\%option, 'database=s', 'host=s', 'user=s', 'password=s', 'dir=s') or pod2usage(2);
my ($command, @ids) = @ARGV;
pod2usage(2) unless ($command // '') eq 'load' || (($command // '') eq 'show' && @ids);

my $dbh = DBI->connect("DBI:mysql:database=$option{database};host=$option{host};mysql_ssl=1;mysql_get_server_pubkey=1", $option{user}, $option{password},
  { RaiseError => 1, PrintError => 0, AutoCommit => 1, mysql_enable_utf8mb4 => 1 });

$command eq 'load' ? load() : show(@ids);
exit 0;

sub load
{
  my %type = map { $_->{title} => $_->{node_id} } @{ read_json("$option{dir}/nodes/nodetype.json") };
  my $rows = 0;
  $dbh->begin_work;
  foreach my $file (sort glob "$option{dir}/nodes/*.json")
  {
    my $type = $type{ basename($file, '.json') } or die "$file isn't named after a nodetype\n";
    foreach my $node (@{ read_json($file) })
    {
      my %row = (%$node, type_nodetype => $type);
      my %more = map { $_ => delete $row{$_} } grep { ref $row{$_} } keys %row;
      $rows += insert('node', \%row);
      $rows += insert($_, { %{ $more{$_} }, "${_}_id" => $row{node_id} }) foreach sort keys %more;
    }
  }
  foreach my $table (qw(links nodegroup nodeparam))
  {
    $rows += insert($table, $_) foreach @{ read_json("$option{dir}/$table.json") };
  }
  $dbh->commit;
  print "Loaded $rows rows from $option{dir}\n";
  return;
}

sub read_json
{
  my ($file) = @_;
  open my $in, '<:raw', $file or die "$file: $!\n";
  my $text = do { local $/ = undef; <$in> };
  close $in or die "$file: $!\n";
  return eval { decode_json($text) } || die "$file: $@";
}

sub insert
{
  my ($table, $row) = @_;
  my %row = %$row;
  $row{vars} = Everything::Settings->to_text($row{vars}) if ref $row{vars};

  my @columns = sort keys %row;
  my $sql = sprintf 'INSERT INTO %s (%s) VALUES (%s)', $dbh->quote_identifier($table),
    join(',', map { $dbh->quote_identifier($_) } @columns), join(',', ('?') x @columns);
  eval { $dbh->prepare_cached($sql)->execute(@row{@columns}); 1 } or die "$table, " . encode_json($row) . ": $@";
  return 1;
}

sub show
{
  my (@node_ids) = @_;
  my @nodes = map { node($_) } sort { $a <=> $b } @node_ids;
  my $text = JSON->new->canonical->pretty->utf8->encode(\@nodes);
  print $text =~ s/^((?: {3})+)/' ' x (length($1) \/ 3)/gemr;
  return;
}

# The node's row in each table its type, and those the type extends, have rows in
sub node
{
  my ($node_id) = @_;
  my $row = $dbh->selectrow_hashref('SELECT * FROM node WHERE node_id=?', undef, $node_id) or die "There is no node $node_id\n";

  my %node = %{ said('node', $row) };
  delete $node{type_nodetype};
  my %seen;
  my $type = $row->{type_nodetype};
  while ($type && !$seen{$type}++)
  {
    my ($tables, $extends) = $dbh->selectrow_array('SELECT sqltable, extends_nodetype FROM nodetype WHERE nodetype_id=?', undef, $type);
    foreach my $table (grep { length } split /,/, $tables // '')
    {
      my $more = $dbh->selectrow_hashref('SELECT * FROM ' . $dbh->quote_identifier($table) . " WHERE ${table}_id=?", undef, $node_id) or next;
      $node{$table} = said($table, $more);
      delete $node{$table}{"${table}_id"};
    }
    $type = $extends;
  }
  return \%node;
}

# A row without the columns that have their default
sub said
{
  my ($table, $row) = @_;
  my $columns = $dbh->selectall_hashref(
    'SELECT column_name AS name, column_default AS value, data_type AS type FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name=?',
    'name', undef, $table);

  my %said;
  foreach my $column (keys %$row)
  {
    my ($value, $default, $type) = ($row->{$column}, @{ $columns->{$column} }{qw(value type)});
    next if defined $value ? defined $default && $value eq $default : !defined $default;
    $said{$column} = $type =~ /int$/ ? 0 + $value : "$value";
  }
  if ($table eq 'setting' && $said{vars})
  {
    my $settings = Everything::Settings->from_text($said{vars});
    $said{vars} = $settings if Everything::Settings->to_text($settings) eq $said{vars};
  }
  return \%said;
}
