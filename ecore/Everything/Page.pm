package Everything::Page;

use Moose;
use namespace::autoclean;
use Everything::Globals;
use Everything::HTTP;
use Everything::PermissionResult::OK;

has 'mimetype' => (is => 'ro', default => 'text/html');
has 'template' => (is => 'ro', default => '');

# Who may see the page: anyone, unless it takes an Everything::Security role, whose rule replaces this
sub check_permission
{
  return Everything::PermissionResult::OK->new;
}

sub display
{
  return {}
}

__PACKAGE__->meta->make_immutable();
1;
