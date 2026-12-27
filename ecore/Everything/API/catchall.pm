use Object::Pad;

class Everything::API::catchall :isa(Everything::API);

use namespace::autoclean;

## no critic (ProhibitBuiltinHomonyms)

# Answers an API address that doesn't exist, the same way for every method the router allows
sub put    { my ($self) = @_; return [$self->HTTP_UNIMPLEMENTED]; }
sub patch  { my ($self) = @_; return [$self->HTTP_UNIMPLEMENTED]; }
sub delete { my ($self) = @_; return [$self->HTTP_UNIMPLEMENTED]; }

1;
