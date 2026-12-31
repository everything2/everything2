package Everything::Settings;

use strict;
use warnings;

use Scalar::Util qw(blessed);

use Everything::Globals;
use Everything::Log;
use Everything::Settings;

=head1 NAME

Everything::Settings - the named values kept with a member or a setting node

=head1 SYNOPSIS

  my $settings = Everything::Settings->of($user);
  $settings->{localTimeUse} = 1;
  Everything::Settings->save($user, $settings);

  my $title = Everything::Settings->named('level titles')->{$level};

=head1 DESCRIPTION

They're one text in the C<vars> column of the C<setting> table, and this is the only place that knows how it's
written. A node object has them too, as C<VARS> and C<set_vars>.

=head1 METHODS

=head2 of($node)

{ name => value } for a node, its row or its id. Nothing if there's no such node.

=cut

sub of
{
  my ($class, $node) = @_;
  $node = _row($class, $node) or return;
  Everything::Log->to_file("settings: node " . ($class->DB->getId($node) // '(unknown)') . " has no 'vars': is it a setting?\n")
    unless exists $node->{vars};
  return $class->from_text($node->{vars});
}

=head2 named($title)

The values of the setting node with this title: none if it isn't there.

=cut

sub named
{
  my ($class, $title) = @_;
  my $setting = $class->DB->getNode($title, 'setting');
  return $setting ? $class->of($setting) : {};
}

=head2 save($node, \%settings)

Save them all: one that isn't given is removed. Only what changed since $node was read is written, over
what's in the database now, so two requests that change different ones both get their way.

=cut

sub save
{
  my ($class, $node, $settings) = @_;
  my $DB = $class->DB;
  $node = _row($class, $node) or return;
  warn "settings: node $node->{node_id} has no 'vars': is it a setting?\n" unless exists $node->{vars};

  # As they'll be when they're read again, in a copy: the caller goes on using theirs (#4751)
  my %new = map { $_ => $settings->{$_} || ' ' } keys %{$settings || {}};
  return if $class->to_text(\%new) eq ($node->{vars} // '');

  my $before = $class->from_text($node->{vars});
  my %changed = map { $_ => $new{$_} } grep { defined $before->{$_} ? $before->{$_} ne $new{$_} =~ s/\A \z//r : $new{$_} ne ' ' } keys %new;
  my @gone    = grep { !exists $new{$_} } keys %$before;

  $DB->transactionWrap(sub {
    my $now = $class->from_text(scalar $DB->sqlSelect('vars', 'setting', 'setting_id=?', 'FOR UPDATE', [ $node->{node_id} ]));
    # One that's new to us and off is only written where there's none
    my %merged = (%new{grep { !defined $before->{$_} } keys %new}, %$now, %changed);
    delete @merged{@gone};
    $node->{vars} = $class->to_text(\%merged);
    $DB->updateNode($node, -1, 1);
  });

  # The signed-in member's are in use by the page being made
  Everything::HTML::processVarsSet($node) if UNIVERSAL::can('Everything::HTML', 'processVarsSet');
  return;
}

sub _row
{
  my ($class, $node) = @_;
  return $node->NODEDATA if blessed $node && $node->isa('Everything::Node');
  $class->DB->getRef($node);
  return ref $node ? $node : undef;    ## no critic (ProhibitExplicitReturnUndef)
}

=head2 from_text($text), to_text(\%settings)

The text is C<name=value&name=value>, by name. In a value, a character that isn't a letter, a digit or C<_> is C<%>
and its two hex digits. That's all there's room for, so one that needs more (a curly quote, a dash, an emoji) stays
as it is. A false value or none is written as a space, and comes back as ''.

=cut

sub from_text
{
  my ($class, $text) = @_;
  return {} unless defined $text && length $text;

  my @parts = split /[=&]/, $text;
  pop @parts if @parts % 2;    # a name with no value at the end
  my %settings = @parts;
  foreach my $value (values %settings)
  {
    $value //= '';
    $value =~ tr/+/ /;
    $value =~ s/%(..)/chr hex $1/ge;
    $value = '' if $value eq ' ';
  }
  return \%settings;
}

sub to_text
{
  my ($class, $settings) = @_;
  return join '&', map { "$_=" . _escape($settings->{$_} || ' ') } sort keys %{$settings || {}};
}

sub _escape
{
  my ($value) = @_;
  return $value =~ s/(\W)/ord $1 < 256 ? sprintf '%%%02x', ord $1 : $1/ger;
}

1;
