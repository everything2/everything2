use Object::Pad;

class Everything::Controller::restricted_superdoc :isa(Everything::Controller::superdoc);

use namespace::autoclean;

# restricted_superdoc inherits from superdoc and uses the same controller
# This enables React page routing for restricted_superdoc nodes
# (e.g., Giant Teddy Bear Suit, Suspension Info)

1;
