package Everything::Security;

use strict;
use warnings;
use Carp ();

=head1 NAME

Everything::Security - who each kind of permission lets in

=head1 DESCRIPTION

The one place that says it, for pages and APIs alike (#4463):

  Permissive        everyone
  NoGuest           anyone signed in
  StaffOnly         Content Editors and admins
  StaffOrDeveloper  Content Editors, edev and admins
  DeveloperOnly     edev and admins
  AdminOnly         admins
  Nobody            no one

A page takes the role of the same name (C<Everything::Security::StaffOnly>), which says where someone
who may not see it goes instead. An API names it in a C<guard> (L<Everything::Guard>).

=cut

my %LETS_IN = (
  Permissive       => sub { return 1 },
  NoGuest          => sub { my ($user) = @_; return !$user->is_guest },
  StaffOnly        => sub { my ($user) = @_; return $user->is_editor || $user->is_admin },
  StaffOrDeveloper => sub { my ($user) = @_; return $user->is_editor || $user->is_developer || $user->is_admin },
  DeveloperOnly    => sub { my ($user) = @_; return $user->is_developer || $user->is_admin },
  AdminOnly        => sub { my ($user) = @_; return $user->is_admin },
  Nobody           => sub { return 0 },
);

# Whether a permission lets this user (an Everything::Node::user) in
sub lets_in
{
  my ($permission, $user) = @_;
  my $rule = $LETS_IN{$permission} or Carp::croak("there's no permission called '$permission'");
  return $rule->($user) ? 1 : 0;
}

sub is_permission { my ($name) = @_; return exists $LETS_IN{$name} }

1;
