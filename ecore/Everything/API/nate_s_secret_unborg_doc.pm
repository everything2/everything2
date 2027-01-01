use Object::Pad;

class Everything::API::nate_s_secret_unborg_doc :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;


# POST /api/nate_s_secret_unborg_doc/unborg -- admin-only (#4468, Refs #4298). The "secret
# escape hatch": instantly un-borgs the requesting admin regardless of the borg timer, by
# clearing the active `borged` var + room `borgd` flag via the shared
# Everything::Node::user::unborg. Replaces the GET-mutation that ran in
# Everything::Page::nate_s_secret_unborg_doc's buildReactData (un-borged you just by
# loading the page).

sub routes {
    return { 'POST /unborg' => 'unborg_self' };
}

sub unborg_self {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    # Non-admins get the easter-egg brush-off (mirrors the old page).
    return [$self->HTTP_OK, {success => 0, message => "Maybe you'd better just stay in there"}]
        unless $user->is_admin;

    my $USER = $user->NODEDATA;
    my $vars = Everything::Settings->of($USER);

    $user->unborg($vars);
    Everything::Settings->save($USER, $vars);
    $self->DB->updateNode($USER, -1);

    return [$self->HTTP_OK, {success => 1, message => "you're unborged"}];
}


1;
