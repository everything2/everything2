use Object::Pad;

class Everything::Controller::debate :isa(Everything::Controller::debatecomment);

use namespace::autoclean;

# Debate Controller
#
# Handles display of debate nodes (usergroup discussion containers).
# Fully inherits from debatecomment controller since debate extends
# debatecomment in the nodetype hierarchy.

1;
