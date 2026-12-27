package TestRoute;

use strict;
use warnings;

=head1 NAME

TestRoute - signed-in JSON requests through the real app (app.psgi)

=head1 SYNOPSIS

    use TestRoute;
    initEverything 'everything';
    my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
    my $r = $route->post($user, "/api/drafts/$id/publish", { ... });   # decoded JSON
    my $r = $route->get(undef, "/api/pagestate?node_id=$id");          # as a guest
    is($route->status, 200);                                           # of the last request

=cut

use JSON;
use URI::Escape qw(uri_escape_utf8);

sub new {
    my ($class, $DB) = @_;
    my $app = eval { do '/var/everything/app.psgi' };
    return unless ref $app eq 'CODE';
    require Plack::Test;
    require HTTP::Request::Common;
    # As Starman does: the body can be read again, which a PUT needs
    my $as_served = sub { my ($env) = @_; return $app->({ %$env, 'psgix.input.buffered' => 1 }) };
    return bless { DB => $DB, test => Plack::Test->create($as_served), status => 0 }, $class;
}

sub status { my ($self) = @_; return $self->{status}; }

# The last response as text, for XML and other pages that aren't JSON
sub content { my ($self) = @_; return $self->{content}; }

sub get { my ($self, $user, $path) = @_; return $self->_send($user, HTTP::Request::Common::GET($path)); }

sub post {
    my ($self, $user, $path, $body) = @_;
    return $self->_send($user, HTTP::Request::Common::POST($path,
        'Content-Type' => 'application/json', Content => encode_json($body || {})));
}

sub put {
    my ($self, $user, $path, $body) = @_;
    return $self->_send($user, HTTP::Request::Common::PUT($path,
        'Content-Type' => 'application/json', Content => encode_json($body || {})));
}

sub delete {    ## no critic (ProhibitBuiltinHomonyms)
    my ($self, $user, $path) = @_;
    return $self->_send($user, HTTP::Request::Common::DELETE($path));
}

# A JSON request whose body is sent as it is
sub raw_post {
    my ($self, $user, $path, $body) = @_;
    return $self->_send($user, HTTP::Request::Common::POST($path,
        'Content-Type' => 'application/json', Content => $body));
}

# What an e2node's (or any node's) page is given: its React contentData
sub page {
    my ($self, $user, $node_id) = @_;
    my $r = $self->get($user, "/api/pagestate?node_id=$node_id");
    return $r->{contentData} || ($r->{e2} || {})->{contentData} || {};
}

sub _send {
    my ($self, $user, $req) = @_;
    if ($user) {
        my $u = $self->{DB}->getNodeById(ref $user ? $user->{node_id} : $user, 'force');
        $req->header(Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}"));
    }
    my $res = $self->{test}->request($req);
    $self->{status}  = $res->code;
    $self->{content} = $res->decoded_content;
    return eval { decode_json($res->content) } || { success => 0, error => 'HTTP ' . $res->code };
}

1;
