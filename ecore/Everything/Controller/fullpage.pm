package Everything::Controller::fullpage;

use Moose;
extends 'Everything::Controller::page';

# TODO: Wind this type down - migrate fullpage nodes to superdoc

__PACKAGE__->meta->make_immutable();
1;
