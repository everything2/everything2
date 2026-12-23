package Everything::Security::Nobody;

use Moose::Role;

use Everything::PermissionResult::PermissionDenied;

# Turns everyone away. A pure gate gets this when its security role isn't one we know.
sub check_permission
{
  my ($self, $REQUEST, $node) = @_;
  return Everything::PermissionResult::PermissionDenied->new;
}

1;
