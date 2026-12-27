package Everything::PermissionResult;

use Moose;

use Everything::Globals;
use Everything::HTTP;

has allowed => (default => '1', is => 'ro');
has redirect => (default => '', is => 'ro');

__PACKAGE__->meta->make_immutable();
1;
