use Object::Pad;

class Everything::API::users :isa(Everything::API::nodes);

use namespace::autoclean;

sub routes {
  my ($self) = @_;

  my $routes = $self->SUPER::routes;
  $routes->{'GET /lookup'} = 'lookup';
  $routes->{'POST /confirm'} = 'confirm';
  $routes->{'GET /confirm_link'} = 'confirm_link';

  return $routes;
}

# What stops an emailed link from being used (invalid_action, expired, no_user, locked), if anything
# does, and the account it's for. We no longer delete the unactivated account of an expired link
# (cleanup is deferred to a safe/phased maintenance job, #4476).
sub _link_problem
{
  my ($self, $username, $action, $expiry) = @_;

  return 'invalid_action' unless $action eq 'activate' || $action eq 'reset';

  my $user = $self->APP->node_by_name($username, 'user');
  return 'expired' if $expiry && time() > $expiry;
  return 'no_user' unless $user;
  return ('locked', $user) if $action eq 'activate' && $user->locked;

  return (undef, $user);
}

# GET /api/users/confirm_link?user=&action=&expiry=
# What the Confirm password page shows for an emailed link before anyone logs in: the login form
# (login_required) or what's wrong with the link, with where to get another. The token isn't sent
# here; confirm() checks it with the password.
sub confirm_link
{
  my ($self, $REQUEST) = @_;

  my ($username, $action, $expiry) = map { $REQUEST->param($_) // '' } qw(user action expiry);
  return [$self->HTTP_OK, { success => 1, state => 'missing_params' }] unless $username && $action;

  my ($problem) = $self->_link_problem($username, $action, $expiry);
  $problem = undef if ($problem // '') eq 'locked';    # confirm() says so, to whoever has the link
  my %answer = (success => 1, state => $problem || 'login_required');

  my $page_link = sub {
    my $page = $self->DB->getNode($_[0], 'superdoc');
    return $page ? "/node/$page->{node_id}" : undef;
  };
  $answer{renewLink} = $page_link->($action eq 'reset' ? 'Reset password' : 'Sign up') if $answer{state} eq 'expired';
  $answer{signupLink} = $page_link->('Sign up') if $answer{state} eq 'no_user';

  return [$self->HTTP_OK, \%answer];
}

# POST /api/users/confirm
# Finalize an account activation or password reset from an emailed token link.
# Body: { username, passwd, token, action ('activate'|'reset'), expiry }
# Validates the token, sets the password, logs the user in, and on activation
# sends the Virgil welcome PM. Replaces the legacy op=login confirm flow (the
# ConfirmPassword superdoc). #4335
sub confirm
{
  my ($self, $REQUEST) = @_;

  my $APP = $self->APP;
  my $DB  = $self->DB;

  my $data = $REQUEST->JSON_POSTDATA;
  $data = {} unless ref $data eq 'HASH';

  my $username = defined $data->{username} ? $data->{username} : '';
  my $passwd   = defined $data->{passwd}   ? $data->{passwd}   : '';
  my $token    = defined $data->{token}    ? $data->{token}    : '';
  my $action   = defined $data->{action}   ? $data->{action}   : '';
  my $expiry   = defined $data->{expiry}   ? $data->{expiry}   : '';
  my $expires  = defined $data->{expires}  ? $data->{expires}  : '';  # "stay logged in" cookie duration

  # This endpoint returns only { success, state } (+ backend-derived profileUrl on activation).
  # The human-readable copy for each state lives in React (ConfirmPassword STATE_COPY, #4511),
  # keyed on state.

  # Required parameters
  unless ($token && $action && $username) {
    return [$self->HTTP_OK, { success => 0, state => 'missing_params' }];
  }

  my ($problem, $user) = $self->_link_problem($username, $action, $expiry);
  $problem = 'login_required' if ($problem // '') eq 'locked' && !$user->good_password_link($action, $expiry, $passwd, $token);
  return [$self->HTTP_OK, { success => 0, state => $problem }] if $problem;

  # Validate the token + finalize (sets the password, security-logs the action).
  unless ($user->use_password_link($action, $expiry, $passwd, $token)) {
    return [$self->HTTP_OK, { success => 0, state => 'login_required' }];
  }

  # Log in with the now-set password (login() adds the response cookie).
  my %login_args = (username => $username, pass => $passwd);
  $login_args{expires} = $expires if $expires;
  $REQUEST->login(%login_args);
  if ($REQUEST->is_guest || $REQUEST->user->title ne $username) {
    return [$self->HTTP_OK, { success => 0, state => 'login_required' }];
  }

  if ($action eq 'reset') {
    return [$self->HTTP_OK, { success => 1, state => 'success_reset' }];
  }

  # Account activation: send the Virgil welcome PM.
  my $virgil = $APP->node_by_name('Virgil', 'user');
  if ($virgil) {
    $virgil->send_message(
      $REQUEST->user,
      q|Welcome to E2! We hope you're enjoying the site. If you haven't already done so, we recommend reading both [E2 Quick Start] and [Links on Everything2] before you start writing anything. If you have any questions or need help, feel free to ask any editor (editors have a $ next to their names in the Other Users list)|,
    );
  }

  return [$self->HTTP_OK, {
    success => 1, state => 'success_activate',
    profileUrl => "/node/" . $REQUEST->user->NODEDATA->{node_id},
  }];
}

# Look up a user by username
# GET /api/users/lookup?username=foo
sub lookup
{
  my ($self, $REQUEST) = @_;

  my $username = $REQUEST->cgi->param('username') || '';
  $username =~ s/^\s+|\s+$//g;

  unless ($username) {
    return [$self->HTTP_OK, { success => 0, error => 'Missing username parameter' }];
  }

  # Look up the user by exact title match
  my $user = $self->DB->getNode($username, 'user');
  unless ($user) {
    return [$self->HTTP_OK, { success => 0, error => "User '$username' not found" }];
  }

  return [$self->HTTP_OK, {
    success => 1,
    user_id => int($user->{node_id}),
    username => $user->{title}
  }];
}

1;
