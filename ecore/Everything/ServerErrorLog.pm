package Everything::ServerErrorLog;

use strict;
use warnings;
use JSON ();
use Plack::Util ();
use Everything::Log;

=head1 NAME

Everything::ServerErrorLog - one log line for every 5xx the app returns

=head1 DESCRIPTION

app.psgi wraps the whole app in this. A 5xx response, whoever made it, is logged where the app's
other errors go (C<server_error> in L<Everything::Log>), as is a request that dies before
the app can answer it; the exception is then thrown again, so the server handles it as before.

    HTTP 500: {"cause":"exception","ip":"192.0.2.1","method":"GET","path":"/title/x","status":500,...}

C<cause> is C<exception> (app.psgi caught it, and logged its text separately), C<no response>,
C<before the app> (with the error, which nothing else logs) or C<returned> (a handler answered
with that status itself).

The line never has the query string, request body or cookies: they can hold passwords and tokens.

=cut

sub wrap {
    my ( $class, $app ) = @_;
    return sub {
        my ($env) = @_;

        my $res;
        unless ( eval { $res = $app->($env); 1 } ) {
            my $err = $@;
            $class->report( $env, 500, 'before the app', $err );
            die $err;    ## no critic (RequireCarping)
        }

        return Plack::Util::response_cb( $res, sub {
            my $status = $_[0][0];
            $class->report( $env, $status, $env->{'e2.server_error'} || 'returned' ) if $status >= 500;
            return;
        } );
    };
}

# Never dies: a problem with the log must not change what the visitor gets.
sub report {
    my ( $class, $env, $status, $cause, $err ) = @_;
    local $@ = undef;
    eval {
        my $line = $class->line( $env, $status, $cause, $err );
        if   ($Everything::CONF) { Everything::Log->server_error($line) }
        else                    { print {*STDERR} "$line\n" }
        1;
    } or print {*STDERR} "could not log an HTTP $status: $@\n";
    return;
}

sub line {
    my ( $class, $env, $status, $cause, $err ) = @_;

    my $path = $env->{REQUEST_URI} // $env->{PATH_INFO} // '';
    $path =~ s/[?#].*//s;

    my %details = (
        method     => $env->{REQUEST_METHOD},
        path       => $path,
        ip         => $env->{HTTP_X_FORWARDED_FOR} || $env->{REMOTE_ADDR},
        user_agent => $env->{HTTP_USER_AGENT},
        trace_id   => $env->{HTTP_X_AMZN_TRACE_ID},
        error      => defined $err ? ( split /\n/, "$err" )[0] : undef,
    );
    for my $key ( keys %details ) {
        if ( defined $details{$key} && length $details{$key} ) {
            $details{$key} = substr $details{$key}, 0, 300;
        }
        else {
            delete $details{$key};
        }
    }

    # ascii also escapes control characters, so it stays one line
    return "HTTP $status: "
      . JSON->new->canonical->ascii->encode( { %details, status => $status + 0, cause => $cause } );
}

1;
