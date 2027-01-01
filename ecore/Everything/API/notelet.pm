use Object::Pad;

class Everything::API::notelet :isa(Everything::API);

use Everything::Notelet;
use namespace::autoclean;

# A member's own notelet, for the Notelet Editor (#4479). Saving is for signed-in members only.
#
#   GET  /api/notelet                                             -> what the editor shows
#   POST /api/notelet/save     { notelet_source, keep_comments } -> save the raw source
#   POST /api/notelet/castrate                                    -> comment out all JS

sub routes {
    return {
        'GET /'          => 'show',
        'POST /save'     => 'save',
        'POST /castrate' => 'castrate',
    };
}

# A guest gets an empty one: the page is open to them, and only saving asks them to sign in
sub show {
    my ($self, $REQUEST) = @_;
    return [$self->HTTP_OK, { success => 1, %{ Everything::Notelet->for_editor($REQUEST->user) } }];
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

    my $error = Everything::Notelet->save($user, $source, $keep_comments);

    return [$self->HTTP_OK, {
        success => 1,
        error   => $error,
        message => $error ? '' : 'Notelet saved successfully!',
        %{ Everything::Notelet->for_editor($user) },
    }];
}

sub castrate {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'You must be logged in to edit your notelet.'}]
        if $user->is_guest;

    Everything::Notelet->castrate($user);

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Notelet castrated successfully!',
        %{ Everything::Notelet->for_editor($user) },
    }];
}

1;
