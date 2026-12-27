package Everything::API::everything_finger;

use Moose;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::everything_finger - who's online

=head1 DESCRIPTION

  GET /api/everything_finger

Public. Everyone in the chatterbox's rooms, by experience, with their flags and where they are. Hidden
members are listed only for viewers with infravision, and how new an account is only for editors.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;
    my $APP = $self->APP;
    my $USER = $REQUEST->user;

    # Build WHERE clause based on infravision setting
    my $wherestr = $USER->infravision ? '' : 'visible=0';

    # Get all users in rooms, ordered by experience
    my $csr = $DB->sqlSelectMany('*', 'room', $wherestr, 'order by experience DESC');

    my @users;
    my $is_editor = $APP->isEditor($USER);

    while (my $row = $csr->fetchrow_hashref) {
        my $uid = $row->{member_user};
        my $user_node = $DB->getNodeById($uid);

        next unless $user_node;

        # Build flags
        my @flags;

        # Invisible flag
        push @flags, {type => 'invisible'} if $row->{visible};

        # Role flags
        push @flags, {type => 'admin'} if $APP->isAdmin($uid);
        push @flags, {type => 'editor'}
            if $APP->isEditor($uid, "nogods") && !$APP->isAdmin($uid);
        push @flags, {type => 'developer'}
            if $APP->isDeveloper($uid, "nogods");

        # Newbie days (only shown to editors)
        if ($is_editor && $row->{unixcreatetime}) {
            my $difftime = time() - $row->{unixcreatetime};
            if ($difftime < 60 * 60 * 24 * 30) {  # Within 30 days
                my $days = int($difftime / (60 * 60 * 24)) + 1;
                push @flags, {type => 'newbie', days => $days};
            }
        }

        # Get room info
        my $room = undef;
        if ($row->{room_id}) {
            my $room_node = $DB->getNodeById($row->{room_id});
            $room = {
                node_id => int($row->{room_id}),
                title => $room_node->{title}
            } if $room_node;
        }

        push @users, {
            user_id => int($uid),
            username => $user_node->{title},
            nick => $row->{nick},
            flags => \@flags,
            room => $room,
            experience => $row->{experience}
        };
    }

    $csr->finish;

    return [$self->HTTP_OK, { success => 1, users => \@users }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
