use Object::Pad;

role Everything::Security::Permissive;

use Everything::PermissionResult::OK;

method check_permission
{
  my ($REQUEST, $node) = @_;
  return Everything::PermissionResult::OK->new;
}

1;
