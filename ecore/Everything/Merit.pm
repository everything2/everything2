package Everything::Merit;

use strict;
use warnings;
use Everything::Globals;
use List::Util qw(max min);

=head1 NAME

Everything::Merit - how well a member's writeups are voted on, as one number

=head1 DESCRIPTION

A member's merit is the average reputation of the middle half of their writeups: the best quarter and the worst quarter
don't count. It's worked out once a day (F<cron/cron_iqm_recalculate.pl>), and kept in C<user.merit>. The average of
everyone who has written enough, and how far they're spread, are in the C<hrstats> setting, for
C<< $user->level_factor >> and the Statistics nodelet.

=head1 METHODS

=head2 of(\%writeups)

The merit of someone with this many writeups at each reputation: C<< { 5 => 2, -1 => 1 } >>.

=cut

sub of
{
  my ($class, $writeups) = @_;
  my $all = 0;
  $all += $_ foreach values %$writeups;
  return 0 if !$all;

  # A quarter needn't be a whole number of writeups, so one can count in part
  my ($from, $to) = ($all / 4, $all * 3 / 4);
  my ($seen, $sum) = (0, 0);
  foreach my $reputation (sort { $a <=> $b } keys %$writeups)
  {
    my $end = $seen + $writeups->{$reputation};
    $sum += $reputation * max(0, min($end, $to) - max($seen, $from));
    $seen = $end;
  }
  return $sum / ($all / 2);
}

=head2 recalculate()

Everyone's, and then the average. Returns how many members' merit changed.

=cut

sub recalculate
{
  my ($class) = @_;
  my $dbh = $class->DB->getDatabaseHandle;

  my %writeups;
  my $csr = $dbh->prepare('SELECT author_user, reputation, COUNT(*) FROM node WHERE type_nodetype = ? GROUP BY author_user, reputation');
  $csr->execute($class->DB->getType('writeup')->{node_id});
  while (my ($author, $reputation, $count) = $csr->fetchrow_array) { $writeups{$author}{$reputation} = $count }

  my $merit = $dbh->selectcol_arrayref('SELECT user_id, merit FROM user', { Columns => [ 1, 2 ] });
  my %now = @$merit;
  my $changed = 0;
  foreach my $author (keys %writeups)
  {
    my $new = $class->of($writeups{$author});
    # The column keeps about six digits
    next if !exists $now{$author} || sprintf('%.5g', $new) eq sprintf('%.5g', $now{$author});
    my $row = $class->DB->getNodeById($author) or next;
    $row->{merit} = $new;
    $class->DB->updateNode($row, -1);
    $changed++;
  }

  $class->recalculate_average;
  return $changed;
}

=head2 recalculate_average()

=cut

sub recalculate_average
{
  my ($class) = @_;
  my ($mean, $stddev) = $class->DB->getDatabaseHandle->selectrow_array('SELECT AVG(merit), STD(merit) FROM user WHERE numwriteups >= 25');
  my $hrstats = $class->APP->node_by_name('hrstats', 'setting');
  $hrstats->set_vars({ %{ $hrstats->VARS }, mean => sprintf('%.4f', $mean // 0), stddev => sprintf('%.4f', $stddev // 0) });
  return;
}

1;
