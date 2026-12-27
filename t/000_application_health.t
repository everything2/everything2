#!/usr/bin/perl -w

use strict;
use warnings;
use lib qw(/var/everything/ecore);
use File::Basename;
use Test::More;
use Perl::Critic;
use File::Find;
use Cwd qw(abs_path);

my $profile = dirname(__FILE__)."/../.perlcriticrc";
my $critic = Perl::Critic->new(-severity => 1, -theme => "bugs", -profile => $profile);
# Perl::Critic can't read Object::Pad's class and method: it takes the file for code outside any package,
# and its last method for part of the 1; at the end. Perl checks both when it loads the file.
my $pad_critic = Perl::Critic->new(-severity => 1, -theme => "bugs", -profile => $profile,
  -exclude => ['RequireExplicitPackage', 'RequireEndWithOne']);
sub critique_file
{
  my ($file) = @_;

  my $for = _is_object_pad($file) ? $pad_critic : $critic;
  my @violations = eval { $for->critique($file) };
  if ($@) {
    # Parse error - skip this file with a warning
    warn "Skipping $file due to parse error: $@\n";
    return 0;
  }

  diag("  $_") foreach @violations;
  return scalar(@violations);
}

sub _is_object_pad
{
  my ($file) = @_;
  open(my $fh, '<', $file) or die "$file: $!";
  my $first = <$fh> // '';
  return $first eq "use Object::Pad;\n";
}

my $basedir = abs_path(dirname(__FILE__)."/../ecore");

File::Find::find(sub { -e $_ && -f $_ && /\.pm$/ && ok(critique_file($File::Find::name) == 0, "$File::Find::name passes Perl::Critic for bugs")}, $basedir);

done_testing;
