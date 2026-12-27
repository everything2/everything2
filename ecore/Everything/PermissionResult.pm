use Object::Pad;

class Everything::PermissionResult;

# Whether someone may see a page and, if they may not, where to send them instead ('' is nowhere:
# Everything::Controller::refuse shows them Permission Denied)
sub allowed { return 1 }
sub redirect { return '' }

1;
