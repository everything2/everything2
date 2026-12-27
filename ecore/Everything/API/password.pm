use Object::Pad;

class Everything::API::password :isa(Everything::API);

use namespace::autoclean;
use utf8;
use Everything::SecurityLog qw(SECLOG_ACCOUNT_LINK_REQUEST);

sub routes {
    return {
        'reset-request' => 'reset_request',
    };
}

my $MINUTES_BETWEEN_LINKS = 5;

# How long until this account can be sent another link; 0 if it can now
sub _minutes_to_wait {
    my ($self, $user) = @_;
    my $seconds = $self->DB->sqlSelect("$MINUTES_BETWEEN_LINKS * 60 - TIMESTAMPDIFF(SECOND, seclog_time, NOW())", 'seclog',
        'seclog_user=' . int($user->{node_id}) . ' AND seclog_event=' . SECLOG_ACCOUNT_LINK_REQUEST, 'ORDER BY seclog_id DESC LIMIT 1');
    return 0 if !$seconds || $seconds <= 0;
    return int(($seconds + 59) / 60);
}

sub reset_request {
    my ($self, $REQUEST) = @_;

    my $APP = $self->APP;
    my $DB = $self->DB;

    my $data = $REQUEST->JSON_POSTDATA;
    my $who = $data->{who} // '';
    my $password = $data->{password} // '';
    my $password_confirm = $data->{passwordConfirm} // '';

    # Validate inputs
    return [$self->HTTP_OK, {success => 0, error => 'Please enter your username or email address'}]
        unless $who;

    return [$self->HTTP_OK, {success => 0, error => 'Please enter a new password'}]
        unless $password;

    return [$self->HTTP_OK, {success => 0, error => "Passwords don't match"}]
        unless $password eq $password_confirm;

    return [$self->HTTP_OK, {success => 0, error => 'Password must be at least 6 characters'}]
        if length($password) < 6;

    # Find user by username or email
    my $user = $DB->getNode($who, 'user');

    if (!$user && $who =~ /^\S+\@\S+\.\S+$/) {
        # Try to find by email
        my @users = $DB->getNodeWhere({email => $who}, 'user');
        $user = $users[0] if @users;
    }

    return [$self->HTTP_OK, {success => 0, error => 'Unknown user or email address'}]
        unless $user;

    # Guest User is not an account anyone can take over by setting a password.
    return [$self->HTTP_OK, {success => 0, error => 'Unknown user or email address'}]
        if $user->{node_id} == $self->CONF->guest_user;

    # One link per account every few minutes, and one request for it at a time. The security log has the
    # time of the last link.
    my $dbh  = $DB->getDatabaseHandle;
    my $lock = "account-link-$user->{node_id}";
    my ($got) = $dbh->selectrow_array('SELECT GET_LOCK(?, 0)', undef, $lock);
    my $wait  = $got ? $self->_minutes_to_wait($user) : $MINUTES_BETWEEN_LINKS;
    my $answer = $wait ? undef : eval { $self->_send_link($user, $password) };
    my $problem = $@;
    $dbh->do('SELECT RELEASE_LOCK(?)', undef, $lock) if $got;
    return $answer if $answer;
    die $problem if !$wait;

    return [$self->HTTP_OK, {success => 0, error => "A link was sent to this account's email address a moment ago. "
        . 'It works with the password you entered then. If it hasn\'t arrived, you can ask for another in '
        . ($wait == 1 ? 'a minute.' : "$wait minutes.")}];
}

# Emails the account its link. It takes effect, with this password, when they follow it.
sub _send_link {
    my ($self, $user, $password) = @_;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Reset tokens are derived from the salt, so a pre-salt account gets its migrated form
    # first (never a hash of its stored value as if that were a password, which for an
    # account with no password would make the no-password marker itself work as one).
    # Only the password columns are written: never the rest of the row (lasttime is a memorial
    # for some accounts).
    unless ($user->{salt}) {
        ($user->{passwd}, $user->{salt}) = $APP->migrated_legacy_password($user);
        $DB->sqlUpdate('user', { passwd => $user->{passwd}, salt => $user->{salt} }, 'user_id=' . int($user->{node_id}));
        if ($DB->{cache}) {
            $DB->{cache}->bumpVersionAndRecache($user);
        } else {
            $DB->sqlInsert('version', { version_id => int($user->{node_id}), version => 1 }, { -version => 'version + 1' });
        }
    }

    my $valid_for_minutes = 20;
    my $activation_valid_for_days = 10;    # as at sign-up
    my ($action, $expiry, $mail_title, $blurb);

    if ($user->{lasttime}) {
        # Existing user - password reset
        $action = 'reset';
        $expiry = time() + $valid_for_minutes * 60;
        $mail_title = 'Everything2 password reset';
        $blurb = 'Your password reset link is on its way.';
    } else {
        # New user - account activation
        $action = 'activate';
        my ($mail_part, $expiry_part) = split /\|/, $user->{passwd};
        $mail_title = 'Welcome to Everything2';
        $blurb = 'You have been sent a new account activation link.';
        # The first link's expiry while that lasts, then a new one
        $expiry = ($expiry_part // '') =~ /\A\d+\z/ && $expiry_part > time()
            ? $expiry_part
            : time() + $activation_valid_for_days * 86400;
    }

    # Generate token link
    my $params = $APP->getTokenLinkParameters($user, $password, $action, $expiry);
    my $confirm_page = $DB->getNode('Confirm password', 'superdoc');

    return [$self->HTTP_OK, {success => 0, error => 'System configuration error'}]
        unless $confirm_page;

    my $link = $APP->urlGen($params, 'no quotes', $confirm_page);

    my $name = $user->{realname} || $user->{title};
    # The site's public host, from configuration. Not $ENV{SERVER_NAME}: under Starman that's
    # the listen address (127.0.0.1), whatever Host the request came in on (#4614).
    my $server_name = $self->CONF->canonical_web_server;

    my $mail = $APP->mail_from_template($mail_title, { name => $name, link => $link, servername => $server_name });
    return [$self->HTTP_OK, {success => 0, error => 'Email template not found'}]
        unless $mail;

    # Send email
    $APP->node2mail($user->{email}, $mail, 1);

    # Log the action
    my $email_display = $user->{email} // '(no email)';
    $APP->securityLog(
        SECLOG_ACCOUNT_LINK_REQUEST,
        $user,
        "$action link requested for [$user->{title}\[user]] ($email_display)"
    );

    return [$self->HTTP_OK, {
        success => 1,
        message => $blurb,
    }];
}


1;
