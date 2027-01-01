use Object::Pad;

class Everything::API::costumes :isa(Everything::API);

use namespace::autoclean;
use Everything::Dates;
use Everything::Guard;
use Everything::Settings;

sub routes {
    return {
        'GET /shop'    => 'shop',
        'POST /buy'    => 'buy_costume',
        'POST /remove' => 'remove_costume',
    };
}

# GET /api/costumes/shop -- whether it's open, what a costume costs the member asking, and what they wear.
sub shop {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    my $cost    = $user->is_admin ? 0 : 30;
    my $costume = $user->VARS->{costume} // '';
    return [$self->HTTP_OK, {
        success        => 1,
        isHalloween    => Everything::Dates->is_halloween ? \1 : \0,
        costumeCost    => $cost,
        currentCostume => $costume,
        hasCostume     => $costume ? \1 : \0,
        canAfford      => int($user->NODEDATA->{GP} || 0) >= $cost ? \1 : \0,
    }];
}

sub buy_costume {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    my $APP = $self->APP;
    my $DB = $self->DB;
    my $VARS = $user->VARS;
    my $USER_DATA = $user->NODEDATA;

    # Check if Halloween period (uses centralized method from Application.pm)
    my $is_halloween = Everything::Dates->is_halloween;
    return [$self->HTTP_OK, {success => 0, error => "The shop is closed. Check back on All Hallows' Eve."}]
        unless $is_halloween;

    my $data = $REQUEST->JSON_POSTDATA;
    my $costume = $data->{costume} // '';

    # Clean costume name
    $costume =~ s/[\[\]<>&]//g;
    $costume =~ s/^\s+|\s+$//g;

    return [$self->HTTP_OK, {success => 0, error => 'Please enter a costume name'}]
        unless length($costume) > 0;

    return [$self->HTTP_OK, {success => 0, error => 'Costume name too long (max 40 characters)'}]
        if length($costume) > 40;

    # Check if costume name conflicts with existing user
    my $user_type = $DB->getType('user');
    my $user_check = $DB->getNode($costume, $user_type);

    return [$self->HTTP_OK, {success => 0, error => 'That costume is also a username! Please try another option.'}]
        if $user_check;

    # Calculate cost (free for admins)
    my $costume_cost = $user->is_admin ? 0 : 30;
    my $user_gp = int($USER_DATA->{GP} || 0);

    return [$self->HTTP_OK, {success => 0, error => 'Your vow of poverty prevents you from buying costumes.'}]
        if $costume_cost > 0 && $VARS->{GPoptout};

    return [$self->HTTP_OK, {success => 0, error => "Not enough GP. You need $costume_cost GP."}]
        if $user_gp < $costume_cost;

    # Apply costume
    $VARS->{costume} = $costume;
    $VARS->{treats} = 0;  # Reset treats counter

    # Deduct GP
    if ($costume_cost > 0) {
        $user->add_gp(-$costume_cost);
    }

    # Save vars
    $user->set_vars($VARS);

    my $new_gp = int($USER_DATA->{GP} || 0);

    return [$self->HTTP_OK, {
        success => 1,
        message => "You're now dressed as \"$costume\"!",
        newCostume => $costume,
        newGP => $new_gp,
    }];
}

sub remove_costume {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    my $APP = $self->APP;
    my $DB = $self->DB;

    # Only editors can remove costumes
    return [$self->HTTP_OK, {success => 0, error => 'Permission denied'}]
        unless $user->is_editor;

    my $data = $REQUEST->JSON_POSTDATA;
    my $username = $data->{username} // '';

    return [$self->HTTP_OK, {success => 0, error => 'Username is required'}]
        unless length($username) > 0;

    # Find the user
    my $target_user = $DB->getNode($username, 'user');

    return [$self->HTTP_OK, {success => 0, error => "User '$username' not found"}]
        unless $target_user;

    my $target_vars = Everything::Settings->of($target_user);

    # Check if they have a costume
    return [$self->HTTP_OK, {success => 0, error => "User '$username' is not wearing a costume"}]
        unless defined $target_vars->{costume};

    my $old_costume = $target_vars->{costume};

    # Remove the costume
    delete $target_vars->{costume};
    Everything::Settings->save($target_user, $target_vars);
    $DB->update_node_except_balances($target_user, -1);

    # Send a notification message from Klaproth
    my $klaproth = $APP->node_by_name('Klaproth', 'user');
    if ($klaproth) {
        $klaproth->send_message(
            $target_user->{node_id},
            'Hey, your costume has been removed because it was deemed abusive. Please choose your costume more carefully next time, or you will lose costume-wearing privileges.'
        );
    }

    return [$self->HTTP_OK, {
        success     => 1,
        message     => "Removed costume \"$old_costume\" from $username",
        username    => $target_user->{title},
        oldCostume  => $old_costume,
    }];
}

# Spends from the member's own balances: one at a time, from fresh values
guard one_at_a_time => qw(buy_costume);


1;
