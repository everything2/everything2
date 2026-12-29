#!/usr/bin/perl
use strict;
use warnings;

# Mistakes that otherwise only show when the line runs, found by reading the code:
#   - calling something on $APP, $DB, $CONF, the request's user or a class that isn't there, such as a function that has moved
#   - calling a method on a row. getNode and getNodeById give a hash: node_by_name and node_by_id give an object.

use lib '/var/everything/ecore', '/var/libraries/lib/perl5';
use FindBin;
use File::Find ();
use Test::More;
use Everything;
use Everything::Application;
use Everything::Configuration;
use Everything::NodeBase;
use Everything::Node::user;

my $root = "$FindBin::Bin/..";
my @files;
File::Find::find({ no_chdir => 1, wanted => sub { push @files, $_ if /\.p[ml]$/ } }, map { "$root/$_" } grep { -d "$root/$_" } qw(ecore tools jobs cron));
cmp_ok(scalar @files, '>', 300, 'there is code to read');

# The code without its comments and documentation, with the line numbers kept
sub code
{
  my ($file) = @_;
  open my $fh, '<', $file or die "$file: $!";
  my $code = do { local $/ = undef; <$fh> };
  close $fh;
  $code =~ s/^__(?:END|DATA)__\n.*//ms;
  $code =~ s{^=\w+.*?^=cut$}{ $& =~ tr/\n//cdr }gmse;
  $code =~ s/(?:^|(?<=\s))#(?:\s.*)?$//gm;
  return $code;
}

sub line { my ($code, $at) = @_; return 1 + (substr($code, 0, $at) =~ tr/\n//) }

my %class = (APP => 'Everything::Application', DB => 'Everything::NodeBase', CONF => 'Everything::Configuration',
  'REQUEST->user' => 'Everything::Node::user');

my $missing = sub {
  my ($code) = @_;
  my @found;
  while ($code =~ /(?:\$|->|::)(APP|DB|CONF|REQUEST->user)->([a-zA-Z_]\w*)/g) {
    push @found, [line($code, $-[0]), "$1->$2"] unless $class{$1}->can($2);
  }
  while ($code =~ /(?<![\w:\$])(Everything(?:::\w+)+)->([a-zA-Z_]\w*)/g) {
    push @found, [line($code, $-[0]), "$1->$2"] unless eval "require $1; 1" && $1->can($2);
  }
  return @found;
};

my $on_a_row = sub {
  my ($code) = @_;
  my @found;
  my $at = 0;
  foreach my $sub (split /^(?=\s*(?:sub|method)\s+\w)/m, $code) {
    while ($sub =~ /(\$\w+)\s*(?:\/\/|\|\|)?=\s*[\$\w>:-]*?\bgetNode(?:ById)?\(/g) {
      my ($row, $end) = ($1, pos $sub);
      my $rest = substr $sub, $end;
      $rest =~ s/\Q$row\E\s*=[^=~].*//s;    # until it's given something else
      push @found, [line($code, $at + $end + $-[0]), "$row->$1"] if $rest =~ /\Q$row\E->([a-zA-Z_]\w*)/;
    }
    $at += length $sub;
  }
  return @found;
};

# The checks find what they're for
is_deeply([ $missing->("  \$APP->node_by_id(1);\n  \$self->APP->no_such_thing(1);\n") ], [[2, 'APP->no_such_thing']], 'a function that is not there is found');
is_deeply([ $missing->("Everything::Chat->recent;\nEverything::Chat->no_such_thing;\nEverything::NoSuchClass->new;") ],
  [[2, 'Everything::Chat->no_such_thing'], [3, 'Everything::NoSuchClass->new']], '... on a class too');
is_deeply([ $on_a_row->("sub x\n{\n  my \$eddie = \$DB->getNode('Cool Man Eddie', 'user');\n  return unless \$eddie;\n  \$eddie->send_message(1);\n}\n") ],
  [[5, '$eddie->send_message']], 'a method called on a row is found');
is_deeply([ $on_a_row->("  my \$n = \$DB->getNodeById(1);\n  \$n = \$APP->get_blessed_node(\$n);\n  \$n->title;\n") ], [], '... but not once it is an object');

my (@missing, @rows);
foreach my $file (sort @files)
{
  my $code = code($file);
  my $name = $file =~ s{^\Q$root\E/}{}r;
  push @missing, map { "$name:$_->[0] $_->[1]" } $missing->($code);
  push @rows,    map { "$name:$_->[0] $_->[1]" } $on_a_row->($code);
}
is_deeply(\@missing, [], 'every call on $APP, $DB, $CONF, the request\'s user or a class is to something that is there') or diag join "\n", @missing;
is_deeply(\@rows, [], 'no method is called on a row') or diag join "\n", @rows;

done_testing;
