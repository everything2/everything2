#!/usr/bin/perl
# page-queries.pl: how many database queries a page takes, and which it makes most. Dev only: it signs in.
#
#   docker exec e2devapp perl /var/everything/tools/page-queries.pl [--user e2e_user --password test123] [--top 10] /title/tomato /user/root
#
# Each page is asked for a few times first, so that what's counted is a request on a warm worker. A query that's
# made several times shows with its numbers and texts taken out; "same" is how many were the very same query again
# (--top lists those too).
use strict;
use warnings;
use lib '/var/libraries/lib/perl5';
use Getopt::Long qw(GetOptions);
use HTTP::Request::Common qw(GET POST);
use JSON qw(encode_json);
use Plack::Test;
use Time::HiRes qw(time);

my ($user, $password, $top) = (undef, 'blah', 0);
die "usage: page-queries.pl [--user NAME --password WORD] [--top N] PAGE...\n"
  unless GetOptions('user=s' => \$user, 'password=s' => \$password, 'top=i' => \$top) && @ARGV;

my $app = do '/var/everything/app.psgi';
die 'no app: ' . ($@ || $! || 'not code') . "\n" unless ref $app eq 'CODE';
my $test = Plack::Test->create($app);

my @cookie;
if ($user)
{
  my $answer = $test->request(POST '/api/sessions/create', 'Content-Type' => 'application/json',
    Content => encode_json({ username => $user, passwd => $password }));
  my ($signed_in) = map { /^(userpass=[^;]+)/ } $answer->header('Set-Cookie');
  die "$user can't sign in with that password\n" unless $signed_in;
  @cookie = (Cookie => $signed_in);
}

our $counting = 0;
my @ran;
{
  # Some of DBI's calls run others of them, so only the outermost counts
  no warnings 'redefine';    ## no critic (ProhibitNoWarnings)
  no strict 'refs';    ## no critic (ProhibitNoStrict)
  my $count = sub { push @ran, join '|', map { $_ // 'NULL' } @_ };
  foreach my $name (qw(DBI::st::execute DBI::db::do), map { "DBI::db::$_" } qw(selectall_arrayref selectrow_array selectrow_arrayref))
  {
    my $call = $name =~ /^DBI::st/ ? DBI::st->can('execute') : DBI::db->can($name =~ s/.*:://r);
    *$name = sub {
      goto &$call if !$counting || ref $_[1];
      $count->($name =~ /^DBI::st/ ? ($_[0]{Statement}, @_[ 1 .. $#_ ]) : @_[ 1, 3 .. $#_ ]);
      local $counting = 0;
      return $call->(@_);
    };
  }
}

foreach my $page (@ARGV)
{
  $test->request(GET $page, @cookie) for 1 .. 3;

  @ran = ();
  $counting = 1;
  my $started = time;
  my $answer  = $test->request(GET $page, @cookie);
  my $took    = time - $started;
  $counting = 0;

  my (%exactly, %kind);
  $exactly{$_}++ foreach @ran;
  $kind{_kind($_)}++ foreach @ran;
  printf "%s %-50s %4d queries, %3d same, %6.1f ms\n", $answer->code, $page, scalar @ran, @ran - keys %exactly, $took * 1000;
  next unless $top;

  printf "  again %s\n", _kind($_) foreach grep { $exactly{$_} > 1 } sort keys %exactly;
  my @most = sort { $kind{$b} <=> $kind{$a} || $a cmp $b } keys %kind;
  printf "  %4d  %s\n", $kind{$_}, $_ foreach grep { defined } @most[ 0 .. $top - 1 ];
}

sub _kind
{
  my ($sql) = @_;
  $sql =~ s/\|.*//s;
  $sql =~ s/'(?:[^'\\]|\\.)*'|\b\d+\b/?/g;
  $sql =~ s/\?(?:\s*,\s*\?)+/?, .../g;
  $sql =~ s/\s+/ /g;
  return substr($sql, 0, 150);
}
