use Object::Pad;

class Everything::API::superbless :isa(Everything::API) :does(Everything::Roles::Bestow);

use namespace::autoclean;
use Everything::SecurityLog qw(:events);
use Everything::Settings;



=head1 Everything::API::superbless

Unified API for admin resource granting functions.

Handles GP, XP, cools, and other admin-only resource grants.

=cut

sub routes
{
    return {
        'POST /grant_gp'    => 'grant_gp',
        'POST /grant_xp'    => 'grant_xp',
        'POST /grant_cools' => 'grant_cools',
        'POST /fiery_hug'   => 'fiery_hug'
    };
}

=head2 grant_gp

Grant GP to users (Superbless). Editors and above can use this.

POST /api/superbless/grant_gp
{
  "users": [
    {"username": "user1", "amount": 10},
    {"username": "user2", "amount": 5}
  ]
}

=cut

sub grant_gp
{
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user->NODEDATA;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Editors and above can superbless GP
    unless ($REQUEST->user->is_editor) {
        return [$self->HTTP_FORBIDDEN, {
            error => 'You have not yet learned that spell.'
        }];
    }

    my $data = $REQUEST->JSON_POSTDATA;
    my $users = $data->{users} || [];

    unless (@$users) {
        return [$self->HTTP_BAD_REQUEST, {
            error => 'No users provided'
        }];
    }

    my @results;

    foreach my $entry (@$users) {
        my $username = $entry->{username};
        my $amount = $entry->{amount};

        next unless $username;

        # Validate amount is a number (positive or negative allowed)
        unless (defined $amount && $amount =~ /^-?\d+$/) {
            push @results, {
                username => $username,
                success => 0,
                error => "Invalid GP value: $amount"
            };
            next;
        }

        my $target_user = $DB->getNode($username, 'user');

        if (!$target_user) {
            push @results, {
                username => $username,
                success => 0,
                error => "User not found: $username"
            };
            next;
        }

        # If superblessing yourself, use current USER to ensure session updates
        if ($target_user->{node_id} == $USER->{node_id}) {
            $target_user = $USER;
        }

        if (Everything::Settings->of($target_user)->{GPoptout}) {
            push @results, { username => $target_user->{title}, success => 0, error => $self->gp_opted_out($target_user) };
            next;
        }

        # Grant/remove GP
        my $target = $APP->get_blessed_node($target_user);
        $target->add_gp($amount);

        # Karma goes the same way, by one
        $target->add_karma($amount <=> 0);

        # Security log
        Everything::SecurityLog->record(SECLOG_SUPERBLESS,
            $USER->{node_id},
            "$target_user->{title} was superblessed $amount GP by $USER->{title}",
            $target_user->{node_id}
        );

        my $new_gp = $target_user->{GP} || 0;
        push @results, {
            username => $target_user->{title},
            success => 1,
            amount => $amount,
            new_total => $new_gp,
            message => "User $target_user->{title} was given $amount GP (now has $new_gp GP)"
        };
    }

    return [$self->HTTP_OK, { results => \@results }];
}

=head2 grant_xp

Grant XP to users (XP Superbless). Admin only - archived/emergency use.

POST /api/superbless/grant_xp
{
  "users": [
    {"username": "user1", "amount": 100}
  ]
}

=cut

sub grant_xp
{
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user->NODEDATA;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Admin only for XP grants
    unless ($REQUEST->user->is_admin) {
        return [$self->HTTP_FORBIDDEN, {
            error => 'Only administrators can grant XP.'
        }];
    }

    my $data = $REQUEST->JSON_POSTDATA;
    my $users = $data->{users} || [];

    unless (@$users) {
        return [$self->HTTP_BAD_REQUEST, {
            error => 'No users provided'
        }];
    }

    my @results;

    foreach my $entry (@$users) {
        my $username = $entry->{username};
        my $amount = $entry->{amount};

        next unless $username;

        # Validate amount
        unless (defined $amount && $amount =~ /^-?\d+$/) {
            push @results, {
                username => $username,
                success => 0,
                error => "Invalid XP value: $amount"
            };
            next;
        }

        my $target_user = $DB->getNode($username, 'user');

        if (!$target_user) {
            push @results, {
                username => $username,
                success => 0,
                error => "User not found: $username"
            };
            next;
        }

        # Adjust XP
        my $target = $APP->get_blessed_node($target_user);
        $target->add_xp($amount);

        # Karma goes the same way, by one
        $target->add_karma($amount <=> 0);

        # Security log
        Everything::SecurityLog->record(SECLOG_XP_SUPERBLESS,
            $USER->{node_id},
            "$target_user->{title} was superblessed $amount XP by $USER->{title}",
            $target_user->{node_id}
        );

        my $new_xp = $target_user->{experience} || 0;
        push @results, {
            username => $target_user->{title},
            success => 1,
            amount => $amount,
            new_total => $new_xp,
            message => "User $target_user->{title} was given $amount XP (now has $new_xp XP)"
        };
    }

    return [$self->HTTP_OK, { results => \@results }];
}

=head2 grant_cools

Grant cools (chings) to users. Admin only.

POST /api/superbless/grant_cools
{
  "users": [
    {"username": "user1", "amount": 5}
  ]
}

=cut

sub grant_cools
{
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user->NODEDATA;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Admin only
    unless ($REQUEST->user->is_admin) {
        return [$self->HTTP_FORBIDDEN, {
            error => 'Only administrators can bestow cools.'
        }];
    }

    my $data = $REQUEST->JSON_POSTDATA;
    my $users = $data->{users} || [];

    unless (@$users) {
        return [$self->HTTP_BAD_REQUEST, {
            error => 'No users provided'
        }];
    }

    my @results;

    foreach my $entry (@$users) {
        my $username = $entry->{username};
        my $amount = $entry->{amount};

        next unless $username;

        # Validate amount (positive only for cools)
        unless (defined $amount && $amount =~ /^\d+$/ && $amount > 0) {
            push @results, {
                username => $username,
                success => 0,
                error => "Invalid cools value: $amount (must be positive)"
            };
            next;
        }

        my $target_user = $DB->getNode($username, 'user');

        if (!$target_user) {
            push @results, {
                username => $username,
                success => 0,
                error => "User not found: $username"
            };
            next;
        }

        my $is_self = ($target_user->{node_id} == $USER->{node_id});
        my $target = $APP->get_blessed_node($DB->getNodeById($target_user->{node_id}, 'force'));
        my $total = $target->add_cools($amount);
        $target->add_karma(1);

        Everything::SecurityLog->record(SECLOG_COOLS_BESTOWED, $USER->{node_id}, $is_self
            ? "$USER->{title} bestowed $amount cools to themselves"
            : ("$target_user->{title} was given $amount cools by $USER->{title}", $target_user->{node_id}));

        my $given = $amount . ($amount == 1 ? ' cool was' : ' cools were') . ' bestowed to ';
        my $now = "$total " . ($total == 1 ? 'cool' : 'cools');
        push @results, {
            username => $target_user->{title},
            success => 1,
            amount => $amount,
            new_total => $total,
            message => $given . ($is_self ? "you (now have $now)" : "$target_user->{title} (now has $now)")
        };
    }

    return [$self->HTTP_OK, { results => \@results }];
}

=head2 fiery_hug

Curse users with -1 GP via Fiery Teddy Bear Suit. Admin only.
Posts public hug message to chatterbox from Fiery Teddy Bear.

POST /api/superbless/fiery_hug
{
  "users": [
    {"username": "user1"},
    {"username": "user2"}
  ]
}

=cut

sub fiery_hug
{
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user->NODEDATA;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Admin only
    unless ($REQUEST->user->is_admin) {
        return [$self->HTTP_FORBIDDEN, {
            error => 'Hands off the bear, bobo.'
        }];
    }

    my $data = $REQUEST->JSON_POSTDATA;
    my $users = $data->{users} || [];

    unless (@$users) {
        return [$self->HTTP_BAD_REQUEST, {
            error => 'No users provided'
        }];
    }

    # Fiery Teddy Bear always curses with -1 GP
    my $gp_penalty = 1;

    my @results;

    # Get Fiery Teddy Bear user for chatbox messages
    my $fiery_teddy = $DB->getNode('Fiery Teddy Bear', 'user');
    my $fiery_teddy_id = $fiery_teddy ? $fiery_teddy->{node_id} : undef;

    foreach my $entry (@$users) {
        my $username = $entry->{username};

        next unless $username;

        my $target_user = $DB->getNode($username, 'user');

        if (!$target_user) {
            push @results, {
                username => $username,
                success => 0,
                error => "User not found: $username"
            };
            next;
        }

        # Post hug message to public chatter
        if ($fiery_teddy_id) {
            $DB->sqlInsert('message', {
                msgtext => '/me hugs ' . $target_user->{title},
                author_user => $fiery_teddy_id,
                for_user => 0,  # 0 is public
                room => $USER->{in_room} || 0
            });
        }

        # Remove GP (penalty), unless they've opted out of GP
        my $target = $APP->get_blessed_node($target_user);
        my $lost = $target->add_gp(-$gp_penalty) ? $gp_penalty : 0;

        $target->add_karma(-1);

        # Security log
        Everything::SecurityLog->record(SECLOG_SUPERBLESS,
            $USER->{node_id},
            "$USER->{title} hugged $target_user->{title} using the [Fiery Teddy Bear suit] for negative $lost GP.",
            $target_user->{node_id}
        );

        push @results, {
            username => $target_user->{title},
            success => 1,
            amount => -$lost,
            message => $lost
                ? "User $target_user->{title} lost $lost GP"
                : "User $target_user->{title} was hugged. " . $self->gp_opted_out($target_user)
        };
    }

    return [$self->HTTP_OK, { results => \@results }];
}


1;
