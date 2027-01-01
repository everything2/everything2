use Object::Pad;

class Everything::API;

use namespace::autoclean;
use Carp ();

use Everything::Globals;
use Everything::HTTP;

# The newest version of the API a module speaks, and the oldest it still answers
sub CURRENT_VERSION { return 1 }
sub MINIMUM_VERSION { my ($self) = @_; return $self->CURRENT_VERSION }

# routes() compiled, when the object is made: a process has one of each API class
field $table;
ADJUST { $table = $self->_compile_routes }

# What this module answers: { 'POST /:id/publish' => 'publish' }, a method and a path (what follows
# /api/<module>), and the handler for them. It gets the request, and then what the path's variables stand for:
#
#   :id, :node_id    a number (any name that is or ends in "id")
#   :name            anything without a slash
#   *title           the rest of the path, slashes and all
#
# A subclass adds to SUPER::routes.
sub routes { return {} }

# [ { path => regex, written => the path, methods => { GET => handler } } ], in the order they're tried: a fixed word before a
# number, that before a name, and the rest of the path last, whatever order they were written in.
sub _compile_routes
{
  my ($self) = @_;
  my $routes = $self->routes;

  my %paths;
  foreach my $route (sort keys %$routes)
  {
    my ($method, $path) = $route =~ m{\A(GET|POST|PUT|DELETE)\s+/(\S*)\z}
      or Carp::croak(ref($self) . ": '$route' isn't a method and a path, like 'GET /:id'");
    my $handler = $routes->{$route};
    Carp::croak(ref($self) . ": there's no '$handler' for '$route'") unless $self->can($handler);

    my @parts = map { _route_part($_) } split m{/}, $path;
    my $order = join '/', map { $_->[0] } @parts;
    my $entry = $paths{$order} ||= { order => $order, path => join('/', map { $_->[1] } @parts), written => $path, methods => {} };
    Carp::croak(ref($self) . ": '$route' is there twice") if $entry->{methods}{$method};
    $entry->{methods}{$method} = $handler;
  }

  my @entries = sort { $a->{order} cmp $b->{order} } values %paths;
  $_->{path} = qr{\A$_->{path}\z}s foreach @entries;
  return \@entries;
}

# How a part of a path sorts among others, and what matches it
sub _route_part
{
  my ($part) = @_;
  return ['3',      '(.+)']     if $part =~ /\A\*/;
  return ['1',      '([0-9]+)'] if $part =~ /\A:(?:\w+_)?id\z/;
  return ['2',      '([^/]+)']  if $part =~ /\A:/;
  return ["0$part", quotemeta $part];
}

# [ [ method, path, handler ] ], for what lists or checks them
method route_table
{
  return [ map { my $entry = $_; map { [ $_, $entry->{written}, $entry->{methods}{$_} ] } sort keys %{$entry->{methods}} } @$table ];
}

method route
{
  my ($REQUEST, $path) = @_;

  my $version = $REQUEST->get_api_version;
  $version = $self->CURRENT_VERSION unless(defined($version));

  if($version == 0 || $version > $self->CURRENT_VERSION)
  {
    return [$self->HTTP_BAD_REQUEST];
  }

  if($version < $self->MINIMUM_VERSION)
  {
    return [$self->HTTP_GONE];
  }

  # The first path that fits is the one that was meant
  foreach my $entry (@$table)
  {
    next unless $path =~ $entry->{path};
    my @found = @{^CAPTURE};
    my $handler = $entry->{methods}{ uc $REQUEST->request_method };
    return $self->$handler($REQUEST, @found) if $handler;
    return [$self->HTTP_OK, { success => 0, error => 'This only answers ' . join(' or ', sort keys %{$entry->{methods}}) }];
  }
  return [$self->HTTP_UNIMPLEMENTED];
}

# Reload the request's user row from the database into the hash every holder already has, and
# drop the cached vars so they rebuild from it.
sub refresh_request_user
{
  my ($self, $REQUEST) = @_;
  my $user = $REQUEST->user or return;
  my $fresh = $self->DB->getNodeById($user->node_id, 'force') or return;
  my $data = $user->NODEDATA;
  if ($data != $fresh) {
    $data->{$_} = $fresh->{$_} for keys %$fresh;
  }
  $user->clear_VARS if $user->can('clear_VARS');
  return $user;
}

# A node id from request input (a param, a JSON field, an array element): the integer when the
# value is all digits, otherwise 0. Use it before an id goes anywhere near SQL; callers already
# treat 0 as "missing". Quiet on junk input (int() would warn, and accept "12 OR 1=1" as 12).
sub as_id
{
  my ($self, $value) = @_;
  return 0 unless defined $value && !ref $value;
  return "$value" =~ /\A\d{1,18}\z/ ? int($value) : 0;
}

# A link a member typed in for others to follow (a podcast's audio, a client's home page):
# returns it trimmed, or undef when it can't be stored. Empty is fine (no link). A link with
# a scheme must use one of these; one without is relative to the site.
my %LINK_SCHEMES = map { $_ => 1 } qw(http https irc ircs ftp);

sub link_url
{
  my ($self, $value) = @_;
  return '' unless defined $value;
  return if ref $value;
  $value =~ s/\A\s+|\s+\z//g;
  return '' if $value eq '';
  return if $value =~ /[\x00-\x1f\x7f]/;
  if (my ($scheme) = $value =~ /\A([A-Za-z][A-Za-z0-9+.\-]*):/) {
    return unless $LINK_SCHEMES{lc $scheme};
  }
  return $value;
}

1;
