package Everything::PermissionResult::RedirectLogin;

use Moose;
extends 'Everything::PermissionResult';

use Everything::ReturnPath;

has allowed => (default => '0', is => 'ro');

# The page the guest asked for; the login page sends them back there after they sign in (#4895).
has return_path => (is => 'ro', isa => 'Maybe[Str]', default => undef);

has redirect => (
  is      => 'ro',
  lazy    => 1,
  default => sub { Everything::ReturnPath::login_url($_[0]->CONF->login_location, $_[0]->return_path) },
);

1;
