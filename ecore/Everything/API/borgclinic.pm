use Object::Pad;

class Everything::API::borgclinic :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;

# POST /api/borgclinic/setborg -- admin-only borg-count setter (#4449, Refs #4298).
# Replaces the render-time saving of numborged in Everything::Page::the_borg_clinic,
# which wrote a user's vars off query params during buildReactData. A user stays
# borged 4 + 2*numborged minutes; negatives are "borg insurance" (instant unborg).

#
# GET /api/borgclinic?clinic_user=<name> -- admin-only: that user's borg count.
sub routes {
    return { 'GET /' => 'show', 'POST /setborg' => 'set_borg_count' };
}

sub show {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, {success => 0, error => 'This page is restricted to administrators.'}]
        unless $REQUEST->user->is_admin;

    my $name = $REQUEST->param('clinic_user');
    return [$self->HTTP_OK, {success => 0, error => 'A user is required'}]
        unless (defined $name && length $name);

    my $target = $self->DB->getNode($name, 'user');
    return [$self->HTTP_OK, {success => 0, error => "Can't find a user \"$name\" on the system!"}]
        unless $target;

    return [$self->HTTP_OK, {
        success    => 1,
        user       => $target->{title},
        user_id    => int($target->{node_id}),
        borg_count => int(Everything::Settings->of($target)->{numborged} || 0),
    }];
}

sub set_borg_count {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $user->is_admin;

    my $data   = $REQUEST->JSON_POSTDATA;
    my $target = $data->{user};
    my $count  = $data->{count};

    return [$self->HTTP_OK, {success => 0, error => 'A user is required'}]
        unless (defined $target && length $target);

    # Integer (negatives allowed for "borg insurance").
    return [$self->HTTP_OK, {success => 0, error => 'Borg count must be an integer'}]
        unless (defined $count && $count =~ /^-?\d+$/);

    my $target_user = $self->DB->getNode($target, 'user');
    return [$self->HTTP_OK, {success => 0, error => "User not found: $target"}]
        unless $target_user;

    # Read-modify-write so only numborged changes (saving a single key alone
    # would wipe the rest of the user's vars).
    my $vars = Everything::Settings->of($target_user);
    $vars->{numborged} = int($count);
    Everything::Settings->save($target_user, $vars);
    $self->DB->updateNode($target_user, -1);

    $self->devLog(
        "Borg Clinic: " . $user->title . " set numborged=" . int($count)
        . " on user " . $target_user->{title});

    return [$self->HTTP_OK, {
        success    => 1,
        user       => $target_user->{title},
        user_id    => int($target_user->{node_id}),
        borg_count => int($count),
    }];
}


1;
