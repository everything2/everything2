use Object::Pad;

class Everything::Request;

use namespace::autoclean;
use Plack::Request;
use Everything::Request::PlackQuery;
use Encode qw(decode_utf8);
use JSON ();

use Everything::Globals;

# The PSGI environment for the current request. app.psgi threads it in with
# `local $Everything::Request::PSGI_ENV = $env;` per request so the (new)
# Plack::Request backing can be built. Package-scoped + localized rather than a
# constructor arg so existing `Everything::Request->new` call sites are
# untouched during the migration.
our $PSGI_ENV;

# Despite the historical name, `cgi` is now the Plack-backed query object
# (Everything::Request::PlackQuery), NOT a CGI.pm instance: CGI is out of the
# request-parsing path. The accessor name and the $query global are kept so the
# ~600 call sites (`$query->param`, `$REQUEST->cgi->...`) are untouched.
field $cgi :param = undef;

method cgi { $cgi = shift if @_; return $cgi //= $self->_build_cgi }

sub param          { my $self = shift; return $self->cgi->param(@_) }
sub header         { my $self = shift; return $self->cgi->header(@_) }
sub cookie         { my $self = shift; return $self->cgi->cookie(@_) }
sub url            { my $self = shift; return $self->cgi->url(@_) }
sub request_method { my $self = shift; return $self->cgi->request_method }
sub path_info      { my $self = shift; return $self->cgi->path_info }
sub script_name    { my $self = shift; return $self->cgi->script_name }

# NEW (additive) Plack::Request backing over the PSGI env. Nothing live reads
# from it yet -- the site still runs entirely on the CGI object above. This is
# the leverage point the migration flips to once the parity harness proves the
# read surface agrees. Lazy + isolated so building it has no effect unless asked.
# NB: do NOT call body-reading accessors (->content/->body_parameters) on this in
# the live path while CGI is primary -- both read psgi.input and the body can
# only be consumed once. Body parity is exercised in the harness with fresh input.
field $req;

method req { return $req //= $self->_build_req }

# Whose request it is, an Everything::Node::user; worked out from the cookie when first asked for
field $user :param = undef;

method user { $user = shift if @_; return $user //= $self->get_current_user }

sub is_guest     { my $self = shift; return $self->user->is_guest }
sub is_admin     { my $self = shift; return $self->user->is_admin }
sub is_developer { my $self = shift; return $self->user->is_developer }
sub is_chanop    { my $self = shift; return $self->user->is_chanop }
sub is_clientdev { my $self = shift; return $self->user->is_clientdev }
sub is_editor    { my $self = shift; return $self->user->is_editor }
sub VARS         { my $self = shift; return $self->user->VARS }

# The node it's about, an Everything::Node
field $node :param = undef;

method node { $node = shift if @_; return $node }

# Cookies (Set-Cookie value strings) produced as a SIDE EFFECT of the request flow
# -- chiefly login() on an explicit credential login (the API /sessions/create +
# /users/confirm flows). login() accumulates the Set-Cookie here and the return-based
# emission path (Everything::APIRouter::output) reads these off the request and folds
# them into the returned Everything::Response. Historically login() ALSO printed the
# Set-Cookie header into the STDOUT capture for the old page-path opLogin; opLogin and
# the capture are both gone (#4335 / #4483 1c), so the print was removed and this
# accumulator is now the single mechanism. See docs/step1-return-based-controllers.md.
field $response_cookies :reader = [];

sub add_response_cookie
{
  my ($self, $cookie) = @_;
  push @{$self->response_cookies}, $cookie if defined $cookie;
  return;
}

# The normalized e2 blob, stashed by Everything::Controller::layout during a render.
# Everything::API::pagestate drives the real render path (route_node) and reads this off
# the request, so the facade serves the IDENTICAL payload the inline page emits -- for
# controller-class nodes (user/e2node/category/*_edit) whose contentData is built inside
# the controller, not by buildNodeInfoStructure. The render's HTML is discarded; only the
# blob is wanted. See docs/pagestate-design.md (2a).
field $pagestate_e2;

method pagestate_e2 { $pagestate_e2 = shift if @_; return $pagestate_e2 }

# The page <head> metadata PRODUCER (an Everything::PageMetadata), stashed by
# Everything::Controller::layout. We stash the producer, not its computed hashref, so a
# normal pageload never pays for ->as_hashref (which rebuilds the JSON-LD graph -- and runs
# a category member COUNT) when nothing reads it. Everything::API::pagestate calls
# ->as_hashref and merges the result into the blob it returns -- the API path is the only
# consumer (React setting <head> on client navigation). Kept OUT of the e2 blob on purpose:
# the inline server render already emits the <head> in HTML, so inlining meta would just
# duplicate the JSON-LD bytes in every hydration payload. See docs/pagestate-design.md.
field $pagestate_meta;

method pagestate_meta { $pagestate_meta = shift if @_; return $pagestate_meta }

# Page class instance - allows reusing the same instance across display() and buildReactData()
# Critical for form-processing pages like Sign Up that cache state between calls
field $page_class_instance;

method page_class_instance { $page_class_instance = shift if @_; return $page_class_instance }

# Return-based page path (#4483, api-driven Step 1). An emission site stashes an
# Everything::Response here instead of printing; mod_perlInit returns it and app.psgi
# finalizes it directly (bypassing the STDOUT capture, immune to the #4237 class). Sites not
# yet converted leave this undef and still print -> app.psgi falls through to the capture, so
# this is a backward-compatible dual-mode.
field $response;

method response { $response = shift if @_; return $response }

# This page's script nonce: the script tags the shell writes carry it, and Everything::Router
# names it in the page's script policy. Built when the shell first asks, so a response with no
# shell (an API reply, a redirect) has none.
field $script_nonce;

method script_nonce { return $script_nonce //= $self->APP->random_hex(16) }
method has_script_nonce { return defined $script_nonce }

# Cache raw STDIN for PUT/PATCH/DELETE requests
# Must be read BEFORE CGI.pm is initialized, as CGI consumes STDIN
# This is read when the request is made, not when it's first asked for
field $raw_stdin_cache = '';

method _raw_stdin_cache { return $raw_stdin_cache }

ADJUST
{
  my $method = uc($ENV{REQUEST_METHOD} || 'GET');
  my $content_length = $ENV{CONTENT_LENGTH} || 0;

  # For PUT/PATCH/DELETE with a body, read STDIN before CGI.pm can consume it
  if ($method =~ /^(PUT|PATCH|DELETE)$/ && $content_length > 0) {
    my $data = '';
    read(STDIN, $data, $content_length);
    $raw_stdin_cache = $data;
  }
}

# A whole-number parameter, or $default when it's missing, zero or not a number. Leading digits
# count ("25abc" is 25), as int() does, but without its warning: scanners send plenty of junk.
sub int_param
{
  my ($self, $name, $default) = @_;
  my ($number) = ($self->param($name) // '') =~ /\A\s*([+-]?[0-9]{1,15})/;
  return $number && int($number) ? int($number) : ($default // 0);
}

sub POSTDATA
{
  my $self = shift;
  my $encoding = $ENV{CONTENT_TYPE} || '';
  my $method = uc($ENV{REQUEST_METHOD} || 'GET');

  # csp-report: the JSON a browser posts to a policy's report-uri
  if($encoding =~ m{^application/(?:json|csp-report)})
  {
    # For PUT/PATCH/DELETE, use our cached STDIN (read when the request was made)
    if ($method =~ /^(PUT|PATCH|DELETE)$/) {
      return $self->_raw_stdin_cache;
    }

    # For POST, read the raw JSON body from the Plack request. CGI.pm used to
    # expose an unparsed body as the pseudo-param 'POSTDATA'; Plack::Request has
    # no such pseudo-param, so go to the body directly via ->content. (This is
    # the change the CGI->Plack backing flip requires for JSON POSTs -- the
    # sessions/login + every JSON-body API endpoint depends on it.)
    return $self->req->content;
  }elsif($encoding =~ m|^application/x-www-form-urlencoded|)
  {
    return $self->param("data");
  }
}

# The request's JSON body: an object, as a hashref. A missing or malformed body, or one that isn't
# an object, is an empty one, so handlers answer it with their own "X is required" message. The few
# routes whose body is a list ask for it with JSON_POSTDATA('list').
sub JSON_POSTDATA
{
  my ($self, $want) = @_;
  my $data = eval { $self->_decoded_postdata };
  return $data if ref $data eq 'HASH' || (($want // '') eq 'list' && ref $data eq 'ARRAY');
  return {};
}

sub _decoded_postdata
{
  my $self = shift;
  my $postdata = $self->POSTDATA;
  return {} unless $postdata;

  my $encoding = $ENV{CONTENT_TYPE} || '';

  # Only decode UTF-8 for application/json requests
  # For form-urlencoded, CGI.pm already handles character decoding
  if ($encoding =~ m|^application/json|)
  {
    $postdata = decode_utf8($postdata);
  }

  return JSON->new->decode($postdata);
}

# The PSGI env for this request: the threaded one under Starman, or a minimal
# env synthesized from %ENV for non-PSGI contexts (cron/CLI/tests that did not
# thread one). Body reads in the fallback default to empty -- callers that need a
# real body in those contexts thread a proper env (the harness/tests do).
sub psgi_env
{
  my $self = shift;
  return $PSGI_ENV if $PSGI_ENV;

  my %env = %ENV;
  unless ($env{'psgi.input'})
  {
    open(my $in, '<', \(my $empty = '')) or die "psgi_env input: $!";
    $env{'psgi.input'} = $in;
  }
  $env{'psgi.url_scheme'} //= ($ENV{HTTPS} ? 'https' : 'http');
  $env{'REQUEST_METHOD'}  //= 'GET';
  return \%env;
}

sub _build_req
{
  my $self = shift;
  return Plack::Request->new($self->psgi_env);
}

sub _build_cgi
{
  my $self = shift;

  # The query object is now Plack-backed. It shares the one Plack::Request with
  # $self->req (a single request parse). CGI.pm is no longer constructed here;
  # the old `new CGI` / `new CGI(\*STDIN)` SCRIPT_NAME gate is obsolete because
  # Plack::Request reads the body from the PSGI env's psgi.input directly.
  my $query = Everything::Request::PlackQuery->new(req => $self->req);

  # Preserve the historical default: `op` is always defined. Many call sites do
  # `$query->param('op') eq '...'`, which would warn/misbehave on undef. CGI's
  # _build_cgi set this; keep it on the mutable param table.
  if (not defined($query->param("op")))
  {
    $query->param("op", "");
  }

  return $query;
}

sub login
{
  my $self = shift;
  $self->user($self->get_current_user(@_));
  return $self->user;
}

sub logout
{
  my $self = shift;
  $self->user($self->APP->node_by_id($self->CONF->guest_user));
  return $self->user;
}

sub get_ip
{
  my $self = shift;
  return $self->APP->getIp;
}

sub get_current_user
{
  my $self = shift;
  my $inputs = {@_};

  my $username = $inputs->{username} || "";
  my $pass = $inputs->{pass} || "";
  my $expires = $inputs->{expires} || "";  # For "remember me" - e.g., '+1y'
  my $originalpass = $pass;
  my $cookie = undef;

  unless ($username && $pass)
  {
    $cookie = $self->cookie($self->CONF->cookiepass);
    if($cookie)
    {
      ($username, $pass) = split(/\|/, $cookie);
    }
  }

  my $user = undef;

  if($username)
  {
    $user = $self->APP->node_by_name($username, 'user');
    # A password sign-in to a name with no account (not a cookie: those are checked below).
    $self->APP->record_failed_signin(undef, $self->get_ip) if !$user && !$cookie && $originalpass;
  }

  if($user)
  {
    if($user->locked)
    {
      # Account is locked
      $user = undef;
    }else{
       unless($cookie)
       {
          # Check for a password reset token
          if($self->param('token'))
          {
            $self->APP->checkToken($user->NODEDATA, $self->param('action'),
              $self->param('expiry'), $self->param('passwd'), $self->param('token'));
          }
       }
      if($username && ($pass || $originalpass))
      {
        # The password rules (formats, legacy and no-password accounts) live in
        # Application::check_password / check_password_cookie.
        if($cookie)
        {
          $user = undef unless $self->APP->check_password_cookie($user->NODEDATA, $pass, $cookie);
        }
        elsif($self->APP->check_password($user->NODEDATA, $originalpass))
        {
          # Stored in an older form: we have the full password now, so store it properly.
          $self->APP->updatePassword($user->NODEDATA, $originalpass)
            if $self->APP->password_needs_upgrade($user->NODEDATA);
          my $login_cookie = $self->make_login_cookie($user, $expires);
          $self->add_response_cookie($login_cookie);  # folded into the Response by APIRouter::output
        }
        else
        {
          $self->APP->record_failed_signin($user->NODEDATA, $self->get_ip);
          $user = undef;
        }
      }else{
        # Username and password not present, could not go any further.
        $user = $self->APP->node_by_id($self->CONF->guest_user);
      }
    }
  }

  $user ||= $self->APP->node_by_id($self->CONF->guest_user);

  # Skip lastseen update for background/idle requests
  # Supports both query parameter (ajaxIdle=1) and header (X-Ajax-Idle: 1)
  my $is_idle_request = $self->param('ajaxIdle') || $ENV{HTTP_X_AJAX_IDLE};
  return $user if !$user || $user->is_guest || $is_idle_request;

  my $TIMEOUT_SECONDS = 4 * 60;

  # Atomically update user's lasttime and get seconds since last seen
  # This replaces the update_lastseen stored procedure
  my $dbh = $self->DB->getDatabaseHandle();
  my $user_id = $user->node_id;
  my ($seconds_since_last, $now);

  $dbh->begin_work;
  my $txn_ok = eval {
    my $sth = $dbh->prepare("
      SELECT TIMESTAMPDIFF(SECOND, lasttime, NOW()), NOW()
      FROM user
      WHERE user_id = ?
      FOR UPDATE
    ");
    $sth->execute($user_id);
    ($seconds_since_last, $now) = $sth->fetchrow_array();

    # Write the same NOW() the SELECT read, so the copy updated below matches the row exactly.
    $dbh->do("UPDATE user SET lasttime = ? WHERE user_id = ?", undef, $now, $user_id) if defined $now;

    $dbh->commit;
    1;
  };
  if (!$txn_ok) {
    my $rollback_ok = eval { $dbh->rollback; 1 };
  }

  my $force_room_insert = 0;

  # User has never logged in before, so seconds_since_last is undef
  if (not defined($seconds_since_last))
  {
    $force_room_insert = 1;
    $seconds_since_last = 0;
  }

  # This is the one writer of lasttime (updateNode never writes it: NodeBase %UPDATE_NEVER_WRITES).
  # Like the other targeted user writes (Application::updatePassword), bump the node version so
  # every other worker reloads its cached copy instead of showing an old "last seen". This
  # worker's copy gets the new time and stays cached, unless something else changed the user
  # meanwhile, in which case it's dropped and reloaded (NodeCache::bumpVersionAndRecache).
  if ($txn_ok && defined $now)
  {
    my $node = $user->NODEDATA;
    $node->{lasttime} = $now;
    if (my $cache = $self->DB->{cache})
    {
      $cache->bumpVersionAndRecache($node);
    }
  }

  $self->APP->insertIntoRoom($user->in_room, $user->NODEDATA, $user->VARS) if($force_room_insert || $seconds_since_last > $TIMEOUT_SECONDS || $self->APP->inDevEnvironment);
  if($ENV{HTTP_USER_AGENT})
  {
    $user->VARS->{browser} = $ENV{HTTP_USER_AGENT};
  }

  # Upon successful log-in, write current browser to VARS
  $self->APP->logUserIp($user->NODEDATA, $user->VARS);
  return $user;
}

sub get_api_version
{
  my ($self) = @_;
 
  my $accept_header = $ENV{HTTP_ACCEPT}; 
  if(defined($accept_header) and my ($version) = $accept_header =~ /application\/vnd\.e2\.v(\d+)/)
  {
    return $version;
  }
  # No API version requested, defaulting to CURRENT_VERSION
  return;
}

sub make_login_cookie
{
  my ($self, $user, $expires) = @_;
  # Accept expires as parameter (from API login) or fall back to CGI param (legacy form login)
  $expires ||= $self->cgi->param('expires') || '';
  # IMPORTANT: Always set path=/ so cookie works site-wide and matches opLogout
  # SameSite=Lax is explicit to prevent privacy extensions from stripping cookies
  # without clear SameSite attributes (browsers default to Lax but extensions may not)
  # HttpOnly + Secure on the login cookie. Secure is off in development, which serves plain HTTP:
  # a Secure cookie would never be sent back there and login would silently fail.
  my $secure = $self->CONF->environment eq 'development' ? 0 : 1;
  return $self->cookie(-name => $self->CONF->cookiepass, -value => $user->title."|".$user->passwd, -expires => $expires, -path => '/', -samesite => 'Lax', -httponly => 1, -secure => $secure);
}

sub truncated_params
{
  my ($self) = @_;

  my @params = $self->cgi->multi_param;

  my $outparams = {};

  foreach my $item (@params)
  {
    my $value = $self->cgi->param($item);
    $value = "" if not defined($value);
    $outparams->{$item} = $item =~ /pass|token|secret/i ? '[not logged]' : substr($value,0,1024);
  }

  return $outparams;
}

1;
