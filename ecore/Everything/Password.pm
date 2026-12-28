package Everything::Password;

use strict;
use warnings;
use Everything::Random qw(random_bytes);

=head1 NAME

Everything::Password - how a password is stored, and how one is checked

=head1 DESCRIPTION

The rules for user.passwd and user.salt, as plain functions that need neither the site nor the database. An
account's own methods (password_matches, change_password and the rest, in Everything::Node::user) are what the
site uses; this is what they're made of. C<$stored> below is anything with C<passwd> and C<salt>, such as a user
row.

=over

=item hashed

salt C<$6$...>, passwd = hash(password, salt). The normal form.

=item legacy

salt C<$6$...>, passwd = LEGACY_PREFIX . hash(old stored value, salt): a migrated pre-salt password.
Those sign-ins compared only the first 10 characters, so the first 10 typed characters (or all of them) are
accepted, and a successful sign-in stores the full password in the normal form.

=item none

NO_PASSWORD, empty or NULL: no usable password. Nothing authenticates against it; a password reset still sets
one. (A stand-in until "locked / no password" is part of the user model.)

=item plaintext

no salt: pre-salt storage not yet migrated.

=back

Accounts awaiting activation store C<token|expiry> with a real salt; they read as hashed and match no password,
which is right.

=cut

sub LEGACY_PREFIX { return 'legacy10:' }
sub NO_PASSWORD   { return '!no-password' }

sub new_salt
{
  my @base64 = ('A' .. 'Z', 'a' .. 'z', 0 .. 9, '.', '/');
  # 64 symbols divide 256 evenly, so masking each byte to 6 bits picks them uniformly.
  return '$6$' . join('', map { $base64[ ord($_) & 63 ] } split //, random_bytes(20));
}

sub hash
{
  my ($cleartext, $salt) = @_;

  # crypt() takes bytes: it downgrades characters up to U+00FF to single bytes and dies on
  # anything higher. Hash those strings as UTF-8 instead. Only strings that would die change,
  # so every existing hash still matches.
  utf8::encode($cleartext) if defined($cleartext) && $cleartext =~ /[^\x00-\xFF]/;

  my $hash = crypt($cleartext, $salt);
  # Salt prefix reveals algorithm, and we store the salt separately anyway
  $hash =~ s/^.*\$//;
  return $hash;
}

# What to store for a new password: (passwd, salt)
sub create
{
  my ($cleartext) = @_;
  my $salt = new_salt();
  return (hash($cleartext, $salt), $salt);
}

# hashed, legacy, none or plaintext
sub form
{
  my ($stored) = @_;
  my $passwd = $stored->{passwd};
  return 'none' if !defined($passwd) || $passwd eq '' || $passwd eq NO_PASSWORD();
  return 'plaintext' unless defined($stored->{salt}) && length($stored->{salt});
  return 'legacy' if index($passwd, LEGACY_PREFIX()) == 0;
  return 'hashed';
}

# Is $cleartext, as typed to sign in, the stored password?
sub matches
{
  my ($stored, $cleartext) = @_;
  return 0 unless defined($cleartext) && length($cleartext);

  my $form = form($stored);
  return 0 if $form eq 'none';

  my ($passwd, $salt) = ($stored->{passwd}, $stored->{salt});
  my @candidates = (substr($cleartext, 0, 10), $cleartext);
  if ($form eq 'plaintext')
  {
    return (grep { $_ eq $passwd } @candidates) ? 1 : 0;
  }
  if ($form eq 'legacy')
  {
    return (grep { LEGACY_PREFIX() . hash($_, $salt) eq $passwd } @candidates) ? 1 : 0;
  }
  return hash($cleartext, $salt) eq $passwd ? 1 : 0;
}

# Stored in an older form, that a sign-in with the full password should replace?
sub is_old_form
{
  my ($stored) = @_;
  my $form = form($stored);
  return ($form eq 'plaintext' || $form eq 'legacy') ? 1 : 0;
}

# What a pre-salt account's (passwd, salt) become: a legacy hash of the stored password, or NO_PASSWORD when
# there is none. Nothing for an account that has a salt. It always gives one, so nothing later mistakes the
# account for unmigrated.
sub salted
{
  my ($stored) = @_;
  return if defined($stored->{salt}) && length($stored->{salt});

  my $salt = new_salt();
  return (NO_PASSWORD(), $salt) if form($stored) eq 'none';
  return (LEGACY_PREFIX() . hash($stored->{passwd}, $salt), $salt);
}

# What proves that an emailed link is ours: it's made from the account's salt, and works for one password, one
# $action ('activate' or 'reset') and one $expiry
sub link_token
{
  my ($salt, $cleartext, $action, $expiry) = @_;

  my $token = hash("$action$cleartext$expiry", $salt);
  # email clients may parse dots at end of links as outside link
  $token =~ s/\.+$//;
  return $token;
}

1;
