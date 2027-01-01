use Object::Pad;

class Everything::Controller::room :isa(Everything::Controller);

use namespace::autoclean;

# Controller for room nodes
# Migrated from Everything::Delegation::htmlpage::room_display_page
# Edit is the base controller's: basicedit

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $DB = $self->DB;
    my $NODE = $node->NODEDATA;

    # (Lock/unlock is now POST /api/chatroom/lock_room, not a ?roomlocked= page
    # mutation -- see Everything::API::chatroom::lock_room + Room.js.)

    my $is_guest = $user->is_guest ? 1 : 0;
    my $roomlocked = $NODE->{roomlocked} || 0;

    # Whether they may go in. The page then asks to, once it's on screen (POST /api/chatroom/change_room).
    my $can_enter = !$is_guest && $node->admits($user) ? 1 : 0;

    # Get doctext for room description (parse E2 links on React side)
    my $doctext = $NODE->{doctext} || '';

    # Get "go outside" superdoc for link
    my $go_outside = $DB->getNode("go outside", "superdocnolinks");
    my $go_outside_id = $go_outside ? $go_outside->{node_id} : 0;

    # Build content data for React
    my $content_data = {
        type => 'room',
        room => {
            node_id => $node->node_id,
            title => $node->title,
            doctext => $doctext,
            roomlocked => $roomlocked ? 1 : 0,
        },
        can_enter => $can_enter,
        go_outside_id => $go_outside_id,
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

1;
