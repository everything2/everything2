use Object::Pad;

class Everything::PermissionResult::PermissionDenied :isa(Everything::PermissionResult);

sub allowed { return 0 }

1;
