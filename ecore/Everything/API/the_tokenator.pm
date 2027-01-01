use Object::Pad;

class Everything::API::the_tokenator :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;


# POST /api/the_tokenator/tokenate -- admin-only (#4455, Refs #4298). Gives users a
# "token" (usable to reset the chatterbox topic): per user, sends a Cool Man Eddie
# notification and increments the user's `tokens` var. Replaces the render-time
# tokenateUser<N> loop in Everything::Page::the_tokenator's buildReactData.

sub routes {
    return { 'POST /tokenate' => 'give_tokens' };
}

sub give_tokens {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Access denied. Admins only.'}]
        unless $user->is_admin;

    my $data  = $REQUEST->JSON_POSTDATA;
    my $users = $data->{users};
    return [$self->HTTP_OK, {success => 0, error => 'No users to tokenate'}]
        unless (ref $users eq 'ARRAY' && @$users);

    my $cme = $self->APP->node_by_name('Cool Man Eddie', 'user');

    my @results;
    foreach my $username (@$users) {
        $username =~ s/^\s+|\s+$//g if defined $username;
        next unless (defined $username && length $username);    # skip blank rows

        my $target = $self->DB->getNode($username, 'user');
        unless ($target) {
            push @results, {success => 0, username => $username, message => "Couldn't find user $username"};
            next;
        }

        # Notify via Cool Man Eddie. Through send_message, so
        # message_forward_to / messageignore apply uniformly (#4142).
        if ($cme) {
            $cme->send_message($target->{node_id},
                'Whoa! Somebody has given you a [token]! Use it to [E2 Gift Shop|reset the chatterbox topic].');
        }

        # +1 token in the user's vars.
        my $v = Everything::Settings->of($target);
        $v->{tokens} = ($v->{tokens} || 0) + 1;
        Everything::Settings->save($target, $v);

        push @results, {success => 1, username => $target->{title},
            message => "User $target->{title} was given one token"};
    }

    return [$self->HTTP_OK, {success => 1, results => \@results}];
}


1;
