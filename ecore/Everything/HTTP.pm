package Everything::HTTP;

use strict;
use warnings;
use Sub::Util qw(set_subname);

=head1 NAME

Everything::HTTP - the HTTP status codes, as methods

=head1 DESCRIPTION

C<use Everything::HTTP> gives a class C<< $self->HTTP_OK >> and the rest, whatever kind of class it is.
An API answers C<HTTP_OK> even to refuse (see CLAUDE.md); the others are for pages and the routers.

=cut

my %STATUS = (
    HTTP_OK                    => 200,
    HTTP_FOUND                 => 302,
    HTTP_SEE_OTHER             => 303,
    HTTP_BAD_REQUEST           => 400,
    HTTP_UNAUTHORIZED          => 401,
    HTTP_FORBIDDEN             => 403,
    HTTP_NOT_FOUND             => 404,
    HTTP_UNIMPLEMENTED         => 405,
    HTTP_CONFLICT              => 409,
    HTTP_GONE                  => 410,
    HTTP_OVER_RATE_LIMIT       => 429,
    HTTP_INTERNAL_SERVER_ERROR => 500,
    HTTP_UNAVAILABLE           => 503,
);

sub import {
    my $class = caller;
    foreach my $name (keys %STATUS) {
        my $status = $STATUS{$name};
        no strict 'refs';    ## no critic (ProhibitNoStrict)
        *{"${class}::$name"} = set_subname("${class}::$name", sub { return $status; });    # named: see Everything::Globals
    }
    return;
}

1;
