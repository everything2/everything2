use Object::Pad;

role Everything::Security::Nobody;

use Everything::PermissionResult::PermissionDenied;

# Turns everyone away. A pure gate gets this when its security role isn't one we know.
method check_permission
{
  my ($REQUEST, $node) = @_;
  return Everything::PermissionResult::PermissionDenied->new;
}

1;
