package Everything::API::notelet;

use Moose;
extends 'Everything::API';

with 'Everything::Roles::Notelet';

# A member's own notelet, for the Notelet Editor (#4479). Saving is for signed-in members only; the
# shared save/castrate/payload logic lives in Everything::Roles::Notelet.
#
#   GET  /api/notelet                                             -> what the editor shows
#   POST /api/notelet/save     { notelet_source, keep_comments } -> save the raw source
#   POST /api/notelet/castrate                                    -> comment out all JS

sub routes {
    return {
        '/'        => 'show',
        'save'     => 'save',
        'castrate' => 'castrate',
    };
}

# A guest gets an empty one: the page is open to them, and only saving asks them to sign in
sub show {
    my ($self, $REQUEST) = @_;
    return [$self->HTTP_OK, { success => 1, %{ $self->notelet_payload($REQUEST->user) } }];
}

sub save {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'You must be logged in to edit your notelet.'}]
        if $user->is_guest;

    my $data = $REQUEST->JSON_POSTDATA;
    $data = {} unless ref $data eq 'HASH';

    my $source        = defined $data->{notelet_source} ? $data->{notelet_source} : '';
    my $keep_comments = $data->{keep_comments} ? 1 : 0;

    my $error = $self->save_notelet($user, $source, $keep_comments);

    return [$self->HTTP_OK, {
        success => 1,
        error   => $error,
        message => $error ? '' : 'Notelet saved successfully!',
        %{ $self->notelet_payload($user) },
    }];
}

sub castrate {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'You must be logged in to edit your notelet.'}]
        if $user->is_guest;

    $self->castrate_notelet($user);

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Notelet castrated successfully!',
        %{ $self->notelet_payload($user) },
    }];
}

__PACKAGE__->meta->make_immutable;
1;
