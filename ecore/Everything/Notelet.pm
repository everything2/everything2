package Everything::Notelet;

use strict;
use warnings;
use Readonly;

=head1 NAME

Everything::Notelet - a member's own HTML in their sidebar (#4479)

=head1 DESCRIPTION

Members write it in the Notelet Editor (F<Everything/API/notelet.pm>). What they wrote is kept as C<noteletRaw>, and
what's shown is a copy, C<noteletScreened>: as much as their level allows, without scripts. Methods take the member's
node object.

=head1 METHODS

=cut

# The Notelet nodelet's node_id, for whether a member has it in their sidebar
Readonly my $NODELET => 1290534;
# How much is kept, whatever the level. The editor stops there too.
Readonly my $MOST_KEPT => 32768;

=head2 max_length($user)

How many characters of it are shown.

=cut

sub max_length
{
  my ($class, $user) = @_;
  return $MOST_KEPT if $user->is_admin;

  my $most = ($user->level || 0) * 100;
  $most = 1000 if $most > 1000;
  $most = 500  if $most < 500;
  return $most + 100 if $user->is_editor;
  return 16384 if $user->has_role('developer');
  return $most;
}

=head2 screen($user, $vars)

Makes the copy that's shown, in C<$vars>. Comments are left out unless the member asked to keep them.

=cut

sub screen
{
  my ($class, $user, $vars) = @_;
  my $shown = $vars->{noteletRaw} || $vars->{personalRaw} || '';
  delete @{$vars}{qw(personalRaw personalScreened)};   # what they were called once

  $shown =~ s/<!--.*?-->//gs unless $vars->{noteletKeepComments};
  $shown = substr $shown, 0, $class->max_length($user);

  # A comment that's left open would hide the rest of the page
  if ($shown =~ /^(.*)<!--(.+?)$/s)
  {
    my ($before, $after) = ($1, $2);
    $shown = "$before<code>&lt;!--</code>$after" if $after !~ /-->/;
  }

  $shown = $class->without_scripts($shown);
  if (length $shown) { $vars->{noteletScreened} = $shown }
  else               { delete $vars->{noteletScreened} }
  return;
}

=head2 without_scripts($text)

=cut

sub without_scripts
{
  my ($class, $text) = @_;
  $text //= '';
  $text =~ s/<script[^>]*>.*?<\/script>//gis;
  $text =~ s/<script[^>]*>//gis;
  $text =~ s/<\/script>//gis;
  return $text;
}

=head2 for_sidebar($user, $vars)

What the Notelet nodelet shows.

=cut

sub for_sidebar
{
  my ($class, $user, $vars) = @_;
  my $has_content = length($vars->{noteletRaw} // '');
  $class->screen($user, $vars) if $has_content && !exists $vars->{noteletScreened};
  return {
    isLocked   => exists $vars->{lockCustomHTML} || exists $vars->{noteletLocked} ? 1 : 0,
    hasContent => $has_content ? 1 : 0,
    content    => $has_content ? $class->without_scripts($vars->{noteletScreened}) : '',
    isGuest    => $user->is_guest ? 1 : 0,
  };
}

=head2 for_editor($user)

What the editor shows: when it opens, and again after each change.

=cut

sub for_editor
{
  my ($class, $user) = @_;
  my $vars = $user->VARS;
  my $raw  = $class->without_scripts($vars->{noteletRaw} || '');
  return {
    notelet_raw      => $raw,
    notelet_screened => $vars->{noteletScreened} || '',
    char_count       => length $raw,
    max_length       => $class->max_length($user),
    user_level       => $user->level || 0,
    notelet_enabled  => index($vars->{nodelets} || '', $NODELET) >= 0 ? 1 : 0,
    keep_comments    => $vars->{noteletKeepComments} ? 1 : 0,
  };
}

=head2 save($user, $text, $keep_comments)

Keeps what they wrote. Returns what to tell them when some of it was too much, or ''.

=cut

sub save
{
  my ($class, $user, $text, $keep_comments) = @_;
  my $vars  = $user->VARS;
  my $error = '';
  $text //= '';

  delete @{$vars}{qw(personalRaw nodeletKeepComments noteletKeepComments)};   # the first two are what they were called once
  $vars->{noteletKeepComments} = 1 if $keep_comments;

  if (length $text > $MOST_KEPT)
  {
    $text  = substr $text, 0, $MOST_KEPT;
    $error = "Content was truncated to $MOST_KEPT characters.";
  }
  if (length $text) { $vars->{noteletRaw} = $text }
  else              { delete $vars->{noteletRaw} }

  $class->screen($user, $vars);
  $user->set_vars($vars);
  return $error;
}

=head2 castrate($user)

Every line becomes a JavaScript comment, and nothing is shown. Lines that are blank or already comments stay as they
are, so doing it twice is the same as once.

=cut

sub castrate
{
  my ($class, $user) = @_;
  my $vars = $user->VARS;
  $vars->{noteletRaw} = join "\n", map { /\S/ && !m{^\s*//} ? "// $_" : $_ } split /\n/, $vars->{noteletRaw} // '', -1;
  $vars->{noteletScreened} = '';
  $user->set_vars($vars);
  return;
}

1;
