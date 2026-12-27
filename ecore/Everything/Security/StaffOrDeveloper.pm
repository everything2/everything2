use Object::Pad;

role Everything::Security::StaffOrDeveloper;

use Everything::Security ();
use Everything::PermissionResult::OK;
use Everything::PermissionResult::PermissionDenied;

# Allows access to editors, developers, and admins
# Used for maintenance nodes and other system pages
method check_permission
{
  my ($REQUEST, $node) = @_;
  return Everything::PermissionResult::OK->new if Everything::Security::lets_in('StaffOrDeveloper', $REQUEST->user);
  return Everything::PermissionResult::PermissionDenied->new;
}

1;
