use Object::Pad;

class Everything::Page::everything_s_best_users_xml_ticker :isa(Everything::Page) :does(Everything::XMLTicker);

use namespace::autoclean;

sub mimetype { return 'application/xml' }

=head1 NAME

Everything::Page::everything_s_best_users_xml_ticker - Everything's Best Users XML Ticker

=head1 DESCRIPTION

Returns XML listing the top 50 users by experience (excluding certain system/legacy users).
Includes experience, writeup count, level value and title.

=head1 METHODS

=head2 generate_xml($REQUEST, $node)

Generates XML listing Everything's best users by experience.

=cut

sub generate_xml {
    my ($self, $REQUEST, $node) = @_;
    my $XG = $self->xml_generator;

    my $skip = {
        'dbrown'=>1,
        'nate'=>1,
        'Webster 1913'=>1,
        'ShadowLost'=>1,
        'EDB'=>1
    };

    my $limit = 50;

    # With room for those who are skipped
    my $ids = $self->DB->{dbh}->selectcol_arrayref(
        'SELECT user_id FROM user ORDER BY experience DESC LIMIT ' . ($limit + keys %$skip));

    my @users;
    foreach my $id (@$ids) {
        last if @users >= 2 * $limit;    # each is followed by a line break
        my $user = $self->APP->node_by_id($id) or next;
        next if exists $skip->{$user->title};

        my $V = $user->VARS;
        push @users, $XG->bestuser(
            "\n ",
            $XG->experience($user->experience),
            " ",
            $XG->writeups($V->{numwriteups}),
            "\n ",
            $XG->e2link({node_id => $user->node_id}, $user->title),
            "\n ",
            $XG->level({value => $user->level}, $V->{level}),
            "\n"
        ), "\n";
    }

    return qq{<?xml version="1.0" encoding="UTF-8" standalone="yes" ?>\n} . $XG->EBU(@users);
}

1;

=head1 SEE ALSO

L<Everything::Page>, L<Everything::XMLTicker>

=cut
