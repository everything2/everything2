use Object::Pad;

class Everything::API::websterbless :isa(Everything::API) :does(Everything::Roles::Bestow);

use namespace::autoclean;
use Everything::SecurityLog qw(:events);

# POST /api/websterbless/bless -- editor/admin-only (#4451, Refs #4298). Blesses users
# who suggested Webster 1913 corrections: per user, sends a thank-you PM from Webster
# 1913, +1 karma, a karma achievement check, +3 GP, and a securityLog entry. Replaces
# the render-time mutation loop in the page.

my $GP_AMOUNT = 3;
my $MOST_AT_ONCE = 10;

sub routes {
    return { '/' => 'webster', 'bless' => 'bless_users' };
}

# GET /api/websterbless -- Webster 1913's id and how many messages they have. Editors only, as the page is.
sub webster {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK,
        {success => 0, error => 'Access denied. This tool is restricted to editors and administrators.'}]
        unless $REQUEST->user->is_editor;

    my $payload = $self->webster_payload;
    return [$self->HTTP_OK, {success => $payload->{error} ? 0 : 1, %$payload}];
}

sub bless_users {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK,
        {success => 0, error => 'Access denied. This tool is restricted to editors and administrators.'}]
        unless ($user->is_editor || $user->is_admin);

    my $data      = $REQUEST->JSON_POSTDATA;
    my $blessings = $data->{blessings};
    return [$self->HTTP_OK, {success => 0, error => 'No users to bless'}]
        unless (ref $blessings eq 'ARRAY' && @$blessings);

    return [$self->HTTP_OK, {success => 0, error => "You can thank up to $MOST_AT_ONCE users at a time"}]
        if @$blessings > $MOST_AT_ONCE;

    my $webster = $self->webster_user;    # shared lookup via Everything::Roles::Bestow (#4497)
    return [$self->HTTP_OK, {success => 0, error => 'Webster 1913 user not found in database.'}]
        unless $webster;

    my @results;
    foreach my $b (@$blessings) {
        my $username = $b->{user};
        $username =~ s/^\s+|\s+$//g if defined $username;
        next unless (defined $username && length $username);    # skip blank rows

        my $recipient = $self->DB->getNode($username, 'user');
        unless ($recipient) {
            push @results, {success => 0, error => "Couldn't find user: $username"};
            next;
        }

        if ($recipient->{node_id} == $user->node_id) {
            push @results, {success => 0, error => "You can't bless yourself"};
            next;
        }

        my $writeup = $b->{writeup};
        $writeup =~ s/^\s+|\s+$//g if defined $writeup;

        my $msg = $self->_send_webster_message($webster, $recipient, $writeup);
        unless ($msg->{success}) {
            push @results,
                {success => 0, error => "Failed to send message to $username: " . ($msg->{error} // '')};
            next;
        }

        # +1 karma (shared write via Everything::Roles::Bestow, #4500)
        $self->award_karma($recipient, 1);

        # +3 GP, unless they've opted out of GP
        my $gp = $self->APP->adjustGP($recipient, $GP_AMOUNT) ? $GP_AMOUNT : 0;

        $self->APP->securityLog(SECLOG_WEBSTERBLESS, $user->NODEDATA,
            $user->title . " [Websterbless|Websterblessed] $recipient->{title} with $gp GP.", $recipient);

        push @results, {success => 1, message => $gp
            ? "User $recipient->{title} was given $gp GP"
            : "User $recipient->{title} was thanked. " . $self->gp_opted_out($recipient)};
    }

    return [$self->HTTP_OK, {success => 1, results => \@results}];
}

# Automated thank-you PM from Webster 1913 to the recipient about the named writeup
# (when provided -- deliberately unchecked free text). Moved from the page.
sub _send_webster_message {
    my ($self, $webster, $recipient, $writeup_name) = @_;

    my $params = {
        from    => $webster,
        to      => $recipient,
        message => (length($writeup_name // '') ? "re [$writeup_name]: " : '')
            . 'Thank you! My servants have attended to any errors.',
    };

    my $result = $self->APP->send_message($params);
    if ($result->{errors}) {
        return {success => 0, error => $result->{errortext} || 'Failed to send message'};
    }
    return {success => 1};
}


1;
