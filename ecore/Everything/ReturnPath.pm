package Everything::ReturnPath;

use strict;
use warnings;

use URI::Escape qw(uri_escape uri_unescape);

=head1 NAME

Everything::ReturnPath - where a visitor goes after signing in

=head1 DESCRIPTION

A guest who opens a page that needs a signed-in member is sent to the login page with that page's
address in C<?return=> (#4895). After signing in, they land back on it.

The return path is only ever a path on this site. C<sanitize> accepts a string that starts with a
single C</> and rejects anything a browser could read as another site: a scheme, C<//host>,
C</\host>, backslashes, or control characters (browsers drop tabs and newlines, so C</\t/host>
becomes C<//host>). Encoded forms are checked too: each percent-decoded layer must pass the same
prefix and control-character rules. Anything that fails gives C<undef>, and the caller falls back
to the default page.

React keeps the same rules in C<react/utils/returnPath.js>, which is the check that runs before the
browser navigates. Keep the two in step.

=cut

our $MAX_LENGTH = 2048;

sub sanitize {
    my ($path) = @_;

    return unless defined $path && !ref $path && length $path;
    return if length($path) > $MAX_LENGTH;
    return unless _is_local( $path, 1 );

    my $layer = $path;
    for ( 1 .. 3 ) {
        my $decoded = uri_unescape($layer);
        last if $decoded eq $layer;
        return unless _is_local( $decoded, 0 );
        $layer = $decoded;
    }

    return $path;
}

# $raw: the string as the browser will read it, where a backslash anywhere can act as a slash.
# Decoded layers keep their backslashes literal, so only the prefix matters there.
sub _is_local {
    my ( $path, $raw ) = @_;

    return 0 unless $path =~ m{\A/};
    return 0 if $path =~ m{\A/[/\\]};
    return 0 if $path =~ m{[\x00-\x1f\x7f]};
    return 0 if $raw && $path =~ m{\\};
    return 1;
}

# The login address for a return path, or the plain login address when the path isn't safe.
sub login_url {
    my ( $login_location, $path ) = @_;

    my $safe = sanitize($path);
    return $login_location unless defined $safe;

    my $bytes = $safe;
    utf8::encode($bytes) if utf8::is_utf8($bytes);
    return $login_location . '?return=' . uri_escape( $bytes, '^A-Za-z0-9\-\._~/' );
}

1;
