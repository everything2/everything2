use Object::Pad;

role Everything::Security::NoGuest;

use Everything::Security ();
use Everything::PermissionResult::OK;
use Everything::PermissionResult::RedirectLogin;

# The one declaration for "this page needs a signed-in member" (#4895). A guest is sent to the login
# page, which brings them back here once they sign in. Search engines visit as guests, so they get
# the redirect too and never index a sign-in message.
method check_permission
{
  my ($REQUEST, $node) = @_;

  unless(Everything::Security::lets_in('NoGuest', $REQUEST->user))
  {
    return Everything::PermissionResult::RedirectLogin->new(
      return_path => scalar _return_path($node),
    );
  }

  return Everything::PermissionResult::OK->new;
}

# The address the guest asked for. On a page render that's the request itself. Through an API
# (/api/pagestate) the request is the API call, so use the node's own address instead.
sub _return_path
{
  my ($node) = @_;

  my $uri = $ENV{REQUEST_URI};
  return $uri if defined $uri && length $uri && $uri !~ m{\A/api/};
  return '/node/' . $node->node_id if $node && $node->can('node_id') && $node->node_id;
  return;
}

1;
