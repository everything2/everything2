use Object::Pad;

class Everything::Page;

use namespace::autoclean;
use Everything::Globals;
use Everything::HTTP;
use Everything::PermissionResult::OK;

sub mimetype { return 'text/html' }

# Who may see the page: anyone, unless it takes an Everything::Security role, whose rule replaces this
sub check_permission
{
  return Everything::PermissionResult::OK->new;
}

sub display
{
  return {}
}

1;
