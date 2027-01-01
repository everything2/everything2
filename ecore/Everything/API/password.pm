use Object::Pad;

class Everything::API::password :isa(Everything::API);

use namespace::autoclean;
use Everything::Links;
use Everything::Markup;
use utf8;
use Everything::Mail;
use Everything::SecurityLog qw(SECLOG_ACCOUNT_LINK_REQUEST);

sub routes {
    return {
        'POST /reset-request' => 'reset_request',
    };
}

my $MINUTES_BETWEEN_LINKS = 5;

# How long until this account can be sent another link; 0 if it can now
sub _minutes_to_wait {
    my ($self, $account) = @_;
    my $seconds = $self->DB->sqlSelect("$MINUTES_BETWEEN_LINKS * 60 - TIMESTAMPDIFF(SECOND, seclog_time, NOW())", 'seclog',
        'seclog_user=' . int($account->node_id) . ' AND seclog_event=' . SECLOG_ACCOUNT_LINK_REQUEST, 'ORDER BY seclog_id DESC LIMIT 1');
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
    my $account = $APP->node_by_name($who, 'user');

    if (!$account && $who =~ /^\S+\@\S+\.\S+$/) {
        # Try to find by email
        my @users = $DB->getNodeWhere({email => $who}, 'user');
        $account = $APP->get_blessed_node($users[0]) if @users;
    }

    return [$self->HTTP_OK, {success => 0, error => 'Unknown user or email address'}]
        unless $account;

    # Guest User is not an account anyone can take over by setting a password.
    return [$self->HTTP_OK, {success => 0, error => 'Unknown user or email address'}]
        if $account->is_guest;

    # One link per account every few minutes, and one request for it at a time. The security log has the
    # time of the last link.
    my $dbh  = $DB->getDatabaseHandle;
    my $lock = 'account-link-' . $account->node_id;
    my ($got) = $dbh->selectrow_array('SELECT GET_LOCK(?, 0)', undef, $lock);
    my $wait  = $got ? $self->_minutes_to_wait($account) : $MINUTES_BETWEEN_LINKS;
    my $answer = $wait ? undef : eval { $self->_send_link($account, $password) };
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
    my ($self, $account, $password) = @_;
    my $APP = $self->APP;

    my $valid_for_minutes = 20;
    my ($action, $expiry, $mail_title, $blurb);

    if ($account->lasttime) {
        # Existing user - password reset
        $action = 'reset';
        $expiry = time() + $valid_for_minutes * 60;
        $mail_title = 'Everything2 password reset';
        $blurb = 'Your password reset link is on its way.';
    } else {
        # New user - account activation
        $action = 'activate';
        my ($mail_part, $expiry_part) = split /\|/, $account->passwd // '';
        $mail_title = 'Welcome to Everything2';
        $blurb = 'You have been sent a new account activation link.';
        # The first link's expiry while that lasts, then a new one
        $expiry = ($expiry_part // '') =~ /\A\d+\z/ && $expiry_part > time()
            ? $expiry_part
            : time() + $account->days_to_activate * 86400;
    }

    # Generate token link
    my $params = $account->password_link($password, $action, $expiry);
    my $confirm_page = $APP->node_by_name('Confirm password', 'superdoc');

    return [$self->HTTP_OK, {success => 0, error => 'System configuration error'}]
        unless $confirm_page;

    my $link = Everything::Markup->escape(Everything::Links->with_query($confirm_page->path, $params));

    my $name = $account->NODEDATA->{realname} || $account->title;
    # The site's public host, from configuration. Not $ENV{SERVER_NAME}: under Starman that's
    # the listen address (127.0.0.1), whatever Host the request came in on (#4614).
    my $server_name = $self->CONF->canonical_web_server;

    my $mail = Everything::Mail->from_template($mail_title, { name => $name, link => $link, servername => $server_name });
    return [$self->HTTP_OK, {success => 0, error => 'Email template not found'}]
        unless $mail;

    # Send email
    Everything::Mail->send($account->email, $mail);

    # Log the action
    my $email_display = $account->email // '(no email)';
    Everything::SecurityLog->record(
        SECLOG_ACCOUNT_LINK_REQUEST,
        $account,
        "$action link requested for [" . $account->title . "\[user]] ($email_display)"
    );

    return [$self->HTTP_OK, {
        success => 1,
        message => $blurb,
    }];
}


1;
