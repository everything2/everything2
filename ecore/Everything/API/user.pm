use Object::Pad;

class Everything::API::user :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;
use Everything::Log;

use Scalar::Util ();
use Everything::ClientAddress;
use Everything::SecurityLog qw(SECLOG_EMAIL_CHANGE);
use Everything::Settings;

sub route {
  my ($self, $REQUEST, $extra) = @_;
  my $method = lc($REQUEST->request_method());

  # GET /api/user/karma and /api/user/sanctity, with ?username=<name> for admins
  if (($extra eq 'karma' || $extra eq 'sanctity') && $method eq 'get') {
    return $self->trinkets($REQUEST, $extra);
  }

  # GET /api/user/available/<username>
  if ($extra =~ m{^available/(.+)$} && $method eq 'get') {
    return $self->check_available($REQUEST, $1);
  }

  # POST /api/user/edit - Update user profile
  if ($extra eq 'edit' && $method eq 'post') {
    return $self->edit_profile($REQUEST);
  }

  # POST /api/user/upload-image - Upload homenode image
  if ($extra eq 'upload-image' && $method eq 'post') {
    return $self->upload_image($REQUEST);
  }

  # POST /api/user/confirm_email - Follow the link sent to a new email address (#4908)
  if ($extra eq 'confirm_email' && $method eq 'post') {
    return $self->confirm_email($REQUEST);
  }

  # POST /api/user/cancel_email_change - Drop a change waiting for confirmation (#4908)
  if ($extra eq 'cancel_email_change' && $method eq 'post') {
    return $self->cancel_email_change($REQUEST);
  }

  # POST /api/user/cure - Cure user infection (admin only)
  if ($extra eq 'cure' && $method eq 'post') {
    return $self->cure_infection($REQUEST);
  }

  # Catchall for unmatched routes
  return $self->$method($REQUEST);
}

=head2 GET /api/user/karma, GET /api/user/sanctity

How many golden (karma) or silver (sanctity) trinkets a member has: your own, or for an admin
the ones of the member in C<?username=>. Members only.

Response: { success, username, node_id, karma } (or sanctity)

=cut

sub trinkets {
  my ($self, $REQUEST, $kind) = @_;

  my $user = $REQUEST->user;
  my $username = $REQUEST->param('username') // '';

  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Login required' }];
  }

  my $target_user = $user;
  if (length $username) {
    unless ($user->is_admin) {
      return [$self->HTTP_OK, { success => 0, error => 'Admin access required' }];
    }

    # A name from an address may have underscores for its spaces
    $target_user = $self->APP->node_by_name($username, 'user')
      || $self->APP->node_by_name($username =~ s/_/ /gr, 'user');
    unless ($target_user) {
      return [$self->HTTP_OK, { success => 0, state => 'no_such_user', error => "User '$username' not found" }];
    }
  }

  return [$self->HTTP_OK, {
    success => 1,
    username => $target_user->title,
    node_id => int($target_user->node_id),
    $kind => int($target_user->$kind)
  }];
}

=head2 GET /api/user/available/<username>

Check if a username is available for registration.

Response:
{
  "available": true|false,
  "username": "the_username"
}

A badly formed name also has "reason": "invalid_format", "problem" (empty, too_long,
bad_characters, no_letters, edge_space, double_space or mixed_separators) and "message".

=cut

sub check_available
{
  my ($self, $REQUEST, $username) = @_;

  my $APP = $self->APP;

  unless ($username) {
    return [$self->HTTP_BAD_REQUEST, {
      error => 'Username required'
    }];
  }

  # URL decode the username
  $username =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/eg;

  # Check username format first, saying which rule it breaks (#4693)
  if (my $problem = Everything::Node::user->name_problem($username)) {
    return [$self->HTTP_OK, {
      available => 0,
      username => $username,
      reason => 'invalid_format',
      problem => $problem,
      message => Everything::Node::user->name_problem_message($problem)
    }];
  }

  # Check if username is taken
  my $taken = Everything::Node::user->name_taken_by($username);

  return [$self->HTTP_OK, {
    available => $taken ? 0 : 1,
    username => $username
  }];
}

# The domain of an address, for the security log: the full address stays private, and only
# letters, digits, dots and hyphens are kept, so it can't carry links or markup into the log.
sub _email_domain
{
  my ($email) = @_;
  return '(none)' unless defined $email && length $email;
  my ($domain) = $email =~ /\@([^\@]*)\z/;
  return '(no domain)' unless defined $domain && length $domain;
  $domain = lc $domain;
  $domain =~ s/[^a-z0-9.-]//g;
  return length $domain ? substr($domain, 0, 80) : '(unreadable domain)';
}

=head2 POST /api/user/edit

Update user profile information.

Accepts JSON with the following fields:
- realname: User's real name
- email: User's email address
- passwd: New password (optional, leave blank to keep current)
- user_doctext: User's bio/homenode text
- mission: Mission drive within everything
- specialties: User's specialties
- employment: School/company
- motto: User's motto
- remove_image: Set to true to remove user image
- bookmark_remove: Array of node IDs of bookmarks to remove
- bookmark_order: Array of node IDs in desired order (reorders bookmarks)

Response:
{
  "success": true|false,
  "changes": ["field1", "field2", ...],
  "error": "Error message if failed"
}

=cut

sub edit_profile {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Must be logged in
  if ($user->is_guest) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'You must be logged in to edit your profile'
    }];
  }

  # Parse JSON POST data
  my $data = $REQUEST->JSON_POSTDATA;
  unless ($data) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Missing or invalid JSON POST data'
    }];
  }

  # Get the node_id of the user being edited
  my $node_id = $data->{node_id};
  unless ($node_id) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Missing node_id parameter'
    }];
  }

  # Load the target user node
  my $target_user = $APP->node_by_id($node_id);
  unless ($target_user && $target_user->type->title eq 'user') {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Invalid user node'
    }];
  }

  # Check permission: can only edit own profile (or admin)
  unless ($user->node_id == $node_id || $user->is_admin) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'You can only edit your own profile'
    }];
  }

  # A new email address must be one we can store and send to (#4914); an empty one clears it.
  # Only a change is checked, so an old address that no longer passes doesn't block other edits.
  # A member's own new address also gets sign up's checks (spam domains, a locked account's
  # address) and waits for confirmation from that address before it's stored (#4908). Admins
  # editing someone else set it directly.
  my $editing_self = $user->node_id == $node_id;
  my $current_email = $target_user->NODEDATA->{email} // '';
  my $new_email_asked = exists $data->{email} ? ($data->{email} // '') : undef;
  my $confirm_new_email = $editing_self && defined $new_email_asked && length $new_email_asked
    && lc($new_email_asked) ne lc($current_email);
  if (defined $new_email_asked && length $new_email_asked && $new_email_asked ne $current_email) {
    if (my $problem = Everything::Node::user->email_problem($new_email_asked)) {
      return [$self->HTTP_OK, { success => 0, code => 'invalid_email', error => $problem }];
    }
  }
  if (length($data->{realname} // '') > Everything::Node::user->max_realname_length) {
    return [$self->HTTP_OK, {
      success => 0,
      code => 'realname_too_long',
      error => 'Real names can be at most ' . Everything::Node::user->max_realname_length . ' characters'
    }];
  }

  # Changing your own password or email needs your current password, so a session alone
  # can't take the account over. Admins editing someone else's profile aren't asked.
  if ($user->node_id == $node_id) {
    my $changing_password = defined $data->{passwd} && length $data->{passwd};
    my $changing_email = exists $data->{email}
      && ($data->{email} // '') ne ($target_user->NODEDATA->{email} // '');
    if ($changing_password || $changing_email) {
      my $current = $data->{current_password} // '';
      unless (length $current) {
        return [$self->HTTP_OK, {
          success => 0,
          code => 'current_password_required',
          error => 'Enter your current password to change your password or email.'
        }];
      }
      unless ($target_user->password_matches($current)) {
        return [$self->HTTP_OK, {
          success => 0,
          code => 'current_password_incorrect',
          error => 'Your current password is incorrect.'
        }];
      }
    }
  }

  # The rest of sign up's checks on a member's own new address come after their password, so
  # they can't be used to test addresses without it.
  if ($confirm_new_email) {
    if (my $problem = $target_user->email_change_problem($new_email_asked)) {
      Everything::SecurityLog->record(SECLOG_EMAIL_CHANGE, $user,
        "Email change refused ($problem->{reason}): " . _email_domain($current_email) . ' -> '
          . _email_domain($new_email_asked) . '; IP: ' . Everything::ClientAddress->current,
        $target_user);
      return [$self->HTTP_OK, { success => 0, code => $problem->{code}, error => $problem->{message} }];
    }
  }

  if (!$editing_self && $target_user->has_sql_console && !$user->has_sql_console
    && (length($data->{passwd} // '')
      || (exists $data->{email} && ($data->{email} // '') ne ($target_user->NODEDATA->{email} // '')))) {
    return [$self->HTTP_OK, {
      success => 0,
      error => "This account's password and email can only be changed by its owner."
    }];
  }

  my $nodedata = $target_user->NODEDATA;
  my $vars = $target_user->VARS || {};
  my @changes = ();
  my $old_email = $nodedata->{email} // '';

  # Update text fields in user table. A member's own new address waits for confirmation.
  foreach my $field ('realname', 'email') {
    next if $field eq 'email' && $confirm_new_email;
    if (exists $data->{$field}) {
      $nodedata->{$field} = $data->{$field} // '';
      push @changes, $field;
    }
  }

  # Update doctext (bio)
  if (exists $data->{user_doctext}) {
    $nodedata->{doctext} = $data->{user_doctext} // '';
    push @changes, 'doctext';
  }

  # Update password if provided
  my $password_changed = 0;
  if ($data->{passwd} && length($data->{passwd}) > 0) {
    $target_user->set_password($data->{passwd});
    push @changes, 'password';
    $password_changed = 1;
  }

  # Update VARS fields (mission, specialties, employment, motto)
  foreach my $varfield ('mission', 'specialties', 'employment', 'motto') {
    if (exists $data->{$varfield}) {
      my $value = $data->{$varfield} // '';
      if (length($value) > 0) {
        $vars->{$varfield} = $value;
      } else {
        delete $vars->{$varfield};
      }
      push @changes, $varfield;
    }
  }

  # Handle image removal
  if ($data->{remove_image}) {
    if ($nodedata->{imgsrc}) {
      my $old_image = '/var/everything/www/' . $nodedata->{imgsrc};
      unlink($old_image) if -f $old_image;
      $nodedata->{imgsrc} = '';
      push @changes, 'image_removed';
    }
  }

  # Handle bookmark removal
  if ($data->{bookmark_remove}) {
    my @bookmarks_to_remove = ref($data->{bookmark_remove}) eq 'ARRAY'
      ? @{$data->{bookmark_remove}}
      : ($data->{bookmark_remove});
    if (@bookmarks_to_remove) {
      my $bookmark_linktype = $APP->node_by_name('bookmark', 'linktype');
      foreach my $bm_id (@bookmarks_to_remove) {
        $DB->sqlDelete('links',
          'from_node=' . $node_id . ' AND to_node=' . int($bm_id) .
          ' AND linktype=' . $bookmark_linktype->node_id);
      }
      push @changes, 'bookmarks_removed:' . scalar(@bookmarks_to_remove);
    }
  }

  # Handle bookmark reordering
  if ($data->{bookmark_order}) {
    my @bookmark_order = ref($data->{bookmark_order}) eq 'ARRAY'
      ? @{$data->{bookmark_order}}
      : ($data->{bookmark_order});
    if (@bookmark_order) {
      my $bookmark_linktype = $APP->node_by_name('bookmark', 'linktype');
      my $linktype_id = $bookmark_linktype->node_id;
      my $order_value = 10;  # Start at 10, increment by 10
      foreach my $bm_id (@bookmark_order) {
        $DB->sqlUpdate('links',
          { food => $order_value },
          'from_node=' . int($node_id) . ' AND to_node=' . int($bm_id) .
          ' AND linktype=' . $linktype_id);
        $order_value += 10;
      }
      push @changes, 'bookmarks_reordered:' . scalar(@bookmark_order);
    }
  }

  # Save the changes
  my $saved = $DB->update_node_except_balances($nodedata, $user->NODEDATA);
  $target_user->set_vars($vars);

  # Record an email change, so there's a history of the addresses an account used (#4907)
  my $new_email = $nodedata->{email} // '';
  if ($saved && lc($new_email) ne lc($old_email)) {
    Everything::SecurityLog->record(SECLOG_EMAIL_CHANGE, $user,
      'Email changed: ' . _email_domain($old_email) . ' -> ' . _email_domain($new_email)
        . '; IP: ' . Everything::ClientAddress->current,
      $target_user);
  }
  # An address set directly (or cleared) replaces any change still waiting for confirmation
  $target_user->cancel_email_change if $saved && $new_email ne $old_email;

  # A member's own new address: send the link to it; the account keeps its address until then
  my $pending;
  if ($confirm_new_email) {
    $pending = $target_user->request_email_change($new_email_asked);
    push @changes, 'email_pending';
    Everything::SecurityLog->record(SECLOG_EMAIL_CHANGE, $user,
      'Email change requested: ' . _email_domain($old_email) . ' -> ' . _email_domain($new_email_asked)
        . '; IP: ' . Everything::ClientAddress->current,
      $target_user);
  }

  my $response = [$self->HTTP_OK, {
    success => 1,
    changes => \@changes,
    ($pending ? (email_pending => $pending) : ()),
  }];

  # If password was changed and user is editing their own profile,
  # return a new login cookie to keep them logged in
  if ($password_changed && $user->node_id == $node_id) {
    # Same cookie as login issues (Request::make_login_cookie): path=/ so it replaces the
    # site-wide cookie carrying the old password hash, plus SameSite, HttpOnly and Secure.
    $response->[2] = { cookie => $REQUEST->make_login_cookie($target_user) };
  }

  return $response;
}

=head2 POST /api/user/confirm_email

Follow the link sent to a new email address (#4908). Body: { token }. The signed-in member's
waiting change is applied when the token is the one sent for it; the address is checked again
first. Response: { success, state, email } where state is confirmed, none, invalid, expired or
refused (with error).

=cut

sub confirm_email
{
  my ($self, $REQUEST) = @_;
  my $APP = $self->APP;
  my $user = $REQUEST->user;
  return [$self->HTTP_OK, { success => 0, state => 'signed_out', error => 'Sign in to confirm your new email address.' }]
    if $user->is_guest;

  my $data = $REQUEST->JSON_POSTDATA;
  my $token = ref $data eq 'HASH' ? ($data->{token} // '') : '';
  my $result = $user->confirm_email_change($token);

  if ($result->{state} eq 'confirmed') {
    Everything::SecurityLog->record(SECLOG_EMAIL_CHANGE, $user,
      'Email changed: ' . _email_domain($result->{old}) . ' -> ' . _email_domain($result->{email})
        . ' (confirmed); IP: ' . Everything::ClientAddress->current,
      $user);
    return [$self->HTTP_OK, { success => 1, state => 'confirmed', email => $result->{email} }];
  }
  if ($result->{state} eq 'refused') {
    Everything::SecurityLog->record(SECLOG_EMAIL_CHANGE, $user,
      "Email change refused at confirmation ($result->{reason}): " . _email_domain($user->NODEDATA->{email})
        . ' -> ' . _email_domain($result->{email} // '') . '; IP: ' . Everything::ClientAddress->current,
      $user);
    return [$self->HTTP_OK, { success => 0, state => 'refused', error => $result->{message} }];
  }

  my %error = (
    none    => 'There is no email change waiting for confirmation on this account.',
    invalid => q{That confirmation link isn't for this account, or it has been replaced by a newer one.},
    expired => 'That confirmation link has expired. Change your email address again to get a new one.',
  );
  return [$self->HTTP_OK, { success => 0, state => $result->{state}, error => $error{$result->{state}} }];
}

=head2 POST /api/user/cancel_email_change

Drop the signed-in member's email change that's waiting for confirmation (#4908).

=cut

sub cancel_email_change
{
  my ($self, $REQUEST) = @_;
  my $user = $REQUEST->user;
  return [$self->HTTP_OK, { success => 0, error => 'You must be signed in.' }] if $user->is_guest;
  $user->cancel_email_change;
  return [$self->HTTP_OK, { success => 1 }];
}

=head2 POST /api/user/upload-image

Upload a homenode image. Accepts multipart/form-data with:
- imgsrc_file: The image file (JPEG, PNG, GIF, WebP or HEIC; up to 12MB)

The image is processed by Everything::HomenodeImage:
- Format identified from the file's contents (not its name or claimed type)
- Auto-oriented, metadata stripped
- Resized if exceeding dimension limits (200x400 normal, 400x800 for level>4 or gods)
- Re-encoded (JPEG, PNG or GIF; WebP becomes PNG, HEIC becomes JPEG)
- Uploaded to S3 with the content type of what was stored
- Queued for moderator approval (except admin uploads for another user)

Response:
{
  "success": true|false,
  "message": "Status message",
  "error": "Error message if failed"
}

=cut

sub upload_image {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;
  my $query = $REQUEST->cgi;

  # Must be logged in
  if ($user->is_guest) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'You must be logged in to upload an image'
    }];
  }

  # Determine target user (admins can upload for other users)
  my $target_user_id = $query->param('target_user_id');
  my $target_user;
  my $is_admin_action = 0;

  if ($target_user_id && $target_user_id != $user->node_id) {
    # Uploading for another user - must be admin
    unless ($user->is_admin) {
      return [$self->HTTP_OK, {
        success => 0,
        error => 'Only admins can upload images for other users'
      }];
    }
    $target_user = $APP->node_by_id($target_user_id);
    unless ($target_user && $target_user->type->title eq 'user') {
      return [$self->HTTP_OK, {
        success => 0,
        error => 'Invalid target user'
      }];
    }
    $is_admin_action = 1;
  } else {
    $target_user = $user;
  }

  my $nodedata = $target_user->NODEDATA;

  # Check if target user is suspended from homenode pics (skip for admin actions)
  if (!$is_admin_action && $target_user->is_suspended('homenodepic')) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Your homenode image privilege has been suspended'
    }];
  }

  # Check if user is allowed to have an image (admins bypass this check)
  unless ($is_admin_action) {
    my $can_have_image = 0;
    my $users_with_image = $DB->getNode('users with image', 'nodegroup');
    if ($target_user->has_role($users_with_image)) {
      $can_have_image = 1;
    } elsif ($target_user->level >= 1) {
      $can_have_image = 1;
    }

    unless ($can_have_image) {
      return [$self->HTTP_OK, {
        success => 0,
        error => 'You must be level 1 or higher to upload a homenode image'
      }];
    }
  }

  # Get uploaded file
  my $fname = $query->upload('imgsrc_file');
  unless ($fname) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'No image file uploaded'
    }];
  }

  # Read the upload. Under the Plack request backing (#4129) it's a Plack::Request::Upload
  # spooled to a temp file; a legacy CGI filehandle is handled defensively.
  my $buf;
  if (ref($fname) && eval { $fname->can('path') }) {
    if (open(my $ufh, '<', $fname->path)) {
      binmode($ufh);
      local $/ = undef;
      $buf = <$ufh>;
      close($ufh);
    }
  } else {
    binmode($fname);
    local $/ = undef;
    $buf = <$fname>;
  }

  my $is_upload = Scalar::Util::blessed($fname) ? 1 : 0;
  my $client_name = ($is_upload && $fname->can('filename')) ? ($fname->filename // '') : '';
  my ($client_ext) = $client_name =~ /\.(\w{1,8})$/;
  $self->_upload_log(
    bytes       => length($buf // ''),
    client_type => ($is_upload && $fname->can('content_type')) ? $fname->content_type : undef,
    client_ext  => lc($client_ext // ''),
  );

  # Identify, decode, orient, strip, resize and re-encode (Everything::HomenodeImage). The
  # browser's file name and claimed type are ignored; the format comes from the bytes.
  my $is_god = $is_admin_action || $target_user->is_admin;
  my $user_level = $target_user->level;
  require Everything::HomenodeImage;
  my $processed = Everything::HomenodeImage->process($buf,
    max_width  => ($user_level > 4 || $is_god) ? 400 : 200,
    max_height => ($user_level > 4 || $is_god) ? 800 : 400,
  );
  unless ($processed->{ok}) {
    return [$self->HTTP_OK, { success => 0, error => $processed->{error} }];
  }
  $self->_upload_log(
    detected => $processed->{format},
    stored_type => $processed->{content_type},
    width => $processed->{width}, height => $processed->{height}, resized => $processed->{resized},
  );

  # Storing needs the production S3 bucket. Elsewhere, report what processing produced so the
  # whole pipeline can still be exercised by hand.
  unless ($self->CONF->environment eq 'production') {
    return [$self->HTTP_OK, {
      success => 0,
      error => "This image is fine ($processed->{width}x$processed->{height} $processed->{content_type}), "
        . 'but uploads are only stored in production.'
    }];
  }

  require Everything::S3;
  my $s3 = Everything::S3->new('homenodeimages');
  unless ($s3) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Could not connect to image storage'
    }];
  }

  my $basename = $self->homenode_image_key($target_user);

  # Upload to S3
  # The stored URL carries the upload time, so each upload is a new URL and can be cached hard.
  unless ($s3->upload_data($basename, $processed->{data},
      { content_type => $processed->{content_type}, cache_control => 'public, max-age=604800' })) {
    $self->_upload_log(outcome => 'storage_failed');
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Failed to upload image. Please try again.'
    }];
  }

  # Update user node with image path (versioned: see image_url in Everything::Node::user)
  $nodedata->{imgsrc} = "/$basename?v=" . time();
  $DB->update_node_except_balances($nodedata, $nodedata);

  # Queue for moderator approval (skip for admin actions - trust the admin)
  unless ($is_admin_action) {
    $DB->getDatabaseHandle()->do(
      'REPLACE INTO newuserimage SET newuserimage_id = ?',
      undef,
      $target_user->node_id
    );
  }

  my $message = 'Image saved.';
  if ($processed->{resized}) {
    $message = "Image saved, resized to $processed->{width}x$processed->{height}.";
  }
  if ($is_admin_action) {
    $message .= " Image uploaded for " . $target_user->title . ".";
  } else {
    $message .= ' Your image will be reviewed by moderators.';
  }

  return [$self->HTTP_OK, {
    success => 1,
    message => $message,
    imgsrc => $nodedata->{imgsrc},
    imgsrc_url => $target_user->image_url,
  }];
}

=head2 POST /api/user/cure

Cure a user's infection (remove bot flag). Admin-only endpoint.

Infection is a primitive bot detection mechanism that flags accounts
created with suspicious characteristics (e.g., from known bad IPs,
or sharing cookies with locked accounts).

Request body (JSON):
{
  "user_id": <node_id of user to cure>
}

Response:
{
  "success": true|false,
  "message": "Status message",
  "error": "Error message if failed"
}

=cut

# Every upload attempt leaves one log line (Everything::Log->event): who, what came in, what
# happened. Refusals are HTTP 200 with success 0, so nothing else would record them.
our $UPLOAD_LOG;    # the line's fields while an upload is being handled

sub _log_the_upload {
  my ($handler, $self, $REQUEST) = @_;
  local $UPLOAD_LOG = {};
  my $response = $self->$handler($REQUEST);

  my $body = (ref($response) eq 'ARRAY' && ref($response->[1]) eq 'HASH') ? $response->[1] : {};
  my %fields = (
    user    => ($REQUEST->user ? $REQUEST->user->title : undef),
    outcome => $body->{success} ? 'stored' : 'refused',
    ($body->{success} ? () : (reason => $body->{error})),
    %{ $UPLOAD_LOG },
  );
  my $target = eval { $REQUEST->cgi->param('target_user_id') };
  $fields{target_user_id} = int($target) if $target;
  Everything::Log->event('homenode_image_upload', \%fields);

  return $response;
}
guard \&_log_the_upload => qw(upload_image);

sub _upload_log {
  my ($self, %fields) = @_;
  $UPLOAD_LOG = { %{ $UPLOAD_LOG || {} }, %fields };
  return;
}

sub cure_infection {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Must be logged in
  if ($user->is_guest) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'You must be logged in'
    }];
  }

  # Admin-only endpoint
  unless ($user->is_admin) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Admin access required to cure infections'
    }];
  }

  # Parse JSON POST data
  my $data = $REQUEST->JSON_POSTDATA;
  unless ($data) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Missing or invalid JSON POST data'
    }];
  }

  # Get user_id parameter
  my $target_user_id = $data->{user_id};
  unless ($target_user_id && $target_user_id =~ /^\d+$/) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Missing or invalid user_id parameter'
    }];
  }

  # Load target user
  my $target_user = $DB->getNodeById(int($target_user_id));
  unless ($target_user && $target_user->{type}{title} eq 'user') {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'User not found'
    }];
  }

  # Check if user is actually infected
  my $target_vars = Everything::Settings->of($target_user);
  unless ($target_vars->{infected}) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'User is not infected'
    }];
  }

  # Cure the infection
  $target_vars->{infected} = 0;
  Everything::Settings->save($target_user, $target_vars);

  # Log the action
  $self->devLog("Admin " . $user->title . " cured infection for user " . $target_user->{title});

  return [$self->HTTP_OK, {
    success => 1,
    message => "Infection cured for user " . $target_user->{title},
    username => $target_user->{title}
  }];
}

# S3 key for a user's homenode image: their id. (Keys used to be the username with non-word
# characters turned into '_', so distinct users like 'foo-bar' and 'foo.bar' shared one image.
# The 'id-' prefix can't occur in those older keys, which stay valid for images already uploaded.)
sub homenode_image_key
{
  my ($self, $user) = @_;
  return 'id-' . int($user->node_id);
}

1;
