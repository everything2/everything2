use Object::Pad;

class Everything::API;

use namespace::autoclean;
use Try::Tiny;
use JSON;

use Everything::Globals;
use Everything::HTTP;

# The newest version of the API a module speaks, and the oldest it still answers
sub CURRENT_VERSION { return 1 }
sub MINIMUM_VERSION { my ($self) = @_; return $self->CURRENT_VERSION }

# Built from routes() on the first request, then kept: a process has one object of each API class
field $route_chooser;

# This compiles the route template into perlcode which does the right thing.
# It supports variables as denoted by :
# We have actions verbs specified as as a token so the route chooser doesn't
# confuse things like /:id and /create
#
# TODO: There's no sanity checking that a variable conforms to a particular pattern such as number or string in particular

sub _build_routechooser
{
  my ($self) = @_;

  my $routes = $self->routes;

  my @compiled_routes;

  foreach my $route(keys %{$routes})
  {
    my $routetarget = $routes->{$route};
    my $original_route = $route;
    $route =~ s/^\///g;

    my $routesections = [split("/",$route)];
    $routesections ||= [];

    my $variables = [];
    my $re_parts = [];

    foreach my $section (@$routesections)
    {
      if(my ($variable) = $section =~ /^:([^:]+)/)
      {
        push @$variables, $variable;

        if($variable eq "id")
        {
          # id is a numeric hint
          push @$re_parts,'(\d+)';
        }else{
          push @$re_parts,'([^\/]+)';
        }
      }else{
        push @$re_parts, quotemeta($section);
      }
    }

    my $pattern = '^' . join('\/',@$re_parts) . '$';
    my $regex = qr/$pattern/;

    my ($method, $arguments) = $routetarget =~ /^([^\(]+)\(?([^\)]*)\)?/;
    $arguments ||= "";

    # Parse argument list into array of variable names
    my @arg_names = split(/[\s,]+/, $arguments);
    @arg_names = grep { $_ } map { (my $name = $_) =~ s/^://; $name } @arg_names;

    push @compiled_routes, {
      regex => $regex,
      variables => $variables,
      method => $method,
      arguments => \@arg_names,
    };
  }

  # Return a closure that does the routing at runtime
  my $subroutineref = sub {
    my $REQUEST = shift;
    my $path = shift;

    foreach my $route (@compiled_routes)
    {
      if(my @captures = $path =~ $route->{regex})
      {
        # Build argument list for method call
        my @method_args = ($REQUEST);

        # Add captured path variables
        foreach my $capture (@captures)
        {
          push @method_args, $capture;
        }

        # Add additional arguments (like constants from route definition)
        foreach my $arg_name (@{$route->{arguments}})
        {
          # If argument starts with $ it's a captured variable reference
          # For now just pass argument names - may need enhancement
          push @method_args, $arg_name if $arg_name;
        }

        my $method = $route->{method};
        return $self->$method(@method_args);
      }
    }

    return [$self->HTTP_UNIMPLEMENTED];
  };

  return $subroutineref;
}

sub routes
{
  return {"/" => "get"}
}

sub get
{
  my ($self, $REQUEST) = @_;
  return [$self->HTTP_UNIMPLEMENTED];
}

sub post
{
  my ($self, $REQUEST) = @_;
  return [$self->HTTP_UNIMPLEMENTED];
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

  $route_chooser ||= $self->_build_routechooser;
  return $route_chooser->($REQUEST, $path);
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
