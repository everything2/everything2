use Object::Pad;

role Everything::Security::StaffOnly;

use Everything::Security ();
use Everything::PermissionResult::OK;
use Everything::PermissionResult::PermissionDenied;

method check_permission
{
  my ($REQUEST, $node) = @_;
  return Everything::PermissionResult::OK->new if Everything::Security::lets_in('StaffOnly', $REQUEST->user);
  return Everything::PermissionResult::PermissionDenied->new;
}

1;
