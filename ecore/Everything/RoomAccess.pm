package Everything::RoomAccess;

use strict;
use warnings;

# Who may enter the chat rooms that aren't open to everyone, by room title. The caller lets
# admins in and checks for a locked room (Everything::Application::canEnterRoom).
my %RULES = (
    'valhalla' => sub { return 0 },    # admins only

    'debriefing room' => sub {
        my ( $USER, $VARS, $APP ) = @_;
        return $APP->inUsergroup( $USER->{user_id}, 'chanops' ) ? 1 : 0;
    },

    # 1000 or more writeups
    'm-noder washroom' => sub {
        my ( $USER, $VARS, $APP ) = @_;
        return ( $VARS->{numwriteups} || 0 ) >= 1000 ? 1 : 0;
    },

    # New members (up to level 3), and those who can help them
    'noders nursery' => sub {
        my ( $USER, $VARS, $APP ) = @_;
        return 1 if $APP->isEditor($USER);
        my $level = $APP->getLevel($USER);
        return $level <= 3 || $level >= 6 ? 1 : 0;
    },
);

sub allows {
    my ( $class, $title, $USER, $VARS, $APP ) = @_;
    my $rule = $RULES{ lc( $title // '' ) } or return 1;
    return $rule->( $USER, $VARS, $APP );
}

1;
