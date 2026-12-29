package Everything::Dates;

use strict;
use warnings;
use POSIX ();
use Time::Local ();
use Everything::Constants;
use Everything::Globals;

=head1 NAME

Everything::Dates - dates as the database has them, and what they're turned into

=head1 SYNOPSIS

  my $age = time - Everything::Dates->epoch($user->createtime);
  my $row = { ends => Everything::Dates->stored(time + 3600) };

=head1 DESCRIPTION

The database has dates as C<2026-12-29 05:30:00>, in UTC, which is also the time zone the servers are in. Pages get
them as they are or as ISO 8601, and format them in the browser (F<react/utils/dateFormat.js>).

=head1 METHODS

=head2 epoch($stored)

Seconds since 1970, or 0 for the zero date.

=cut

sub epoch
{
  my ($class, $stored) = @_;
  my ($date, $time) = split ' ', $stored;
  my ($year, $month, $day) = split /-/, $date;
  return 0 if $year eq '0000';
  my ($hour, $minute, $second) = split /:/, $time;
  return Time::Local::timegm($second, $minute, $hour, $day, $month - 1, $year);
}

=head2 stored($epoch)

The other way round.

=cut

sub stored
{
  my ($class, $epoch) = @_;
  return POSIX::strftime('%Y-%m-%d %H:%M:%S', localtime $epoch);
}

=head2 iso($stored)

As C<2026-12-29T05:30:00Z>, or nothing without a date.

=head2 iso_if_known($stored)

The same, for a date that's really known: nothing for the zero date, or for E2's birthday, which stands in for "no
date" in columns that can't be empty.

=cut

sub iso
{
  my ($class, $stored) = @_;
  return unless $stored;
  return $stored =~ s/ /T/r . 'Z';
}

sub iso_if_known
{
  my ($class, $stored) = @_;
  return unless $stored && $stored =~ /\A[1-9]\d{3}-\d\d-\d\d \d\d:\d\d:\d\d\z/;
  return if $stored eq Everything::Constants->ZERO_DATE_SENTINEL;
  return $class->iso($stored);
}

=head2 in_words($epoch, $settings)

As C<Tuesday, December 29, 2026 at 5:30:00>. That's the server's time, unless somebody's settings say to use their
own (C<localTimeUse>, with C<localTimeOffset> and C<localTimeDST>). C<localTime12hr> in them makes it AM and PM,
whoever's time it is.

=cut

sub in_words
{
  my ($class, $epoch, $settings) = @_;
  $settings //= {};
  if ($settings->{localTimeUse})
  {
    $epoch += $settings->{localTimeOffset} || 0;
    $epoch += 3600 if $settings->{localTimeDST};
  }

  my @when = localtime $epoch;
  my ($hour, $half) = ($when[2], '');
  ($hour, $half) = ($hour % 12 || 12, $hour < 12 ? ' AM' : ' PM') if $settings->{localTime12hr};
  return POSIX::strftime("%A, %B $when[3], %Y at $hour:%M:%S$half", @when);
}

=head2 is_halloween()

Whether it's the time of year for costumes, October 25 to November 2. C<force_halloween_mode> in the configuration
makes it that all year.

=cut

sub is_halloween
{
  my ($class) = @_;
  return 1 if $class->CONF->force_halloween_mode;
  my ($day, $month) = (localtime)[3, 4];
  return ($month == 9 && $day >= 25) || ($month == 10 && $day <= 2) ? 1 : 0;
}

1;
