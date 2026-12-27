use Object::Pad;

class Everything::PermissionResult::RedirectLogin :isa(Everything::PermissionResult);

use namespace::autoclean;
use Everything::Globals;
use Everything::ReturnPath;

# The page the guest asked for; the login page sends them back there after they sign in (#4895).
field $return_path :param :reader = undef;

sub allowed { return 0 }

method redirect { return Everything::ReturnPath::login_url($self->CONF->login_location, $return_path) }

1;
