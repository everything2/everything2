#!/usr/bin/perl
# A member's new email address is confirmed from that address before it's stored (#4908).
#
# POST /api/user/edit used to store any new address on the member's word (and current password).
# Now a member's own new address gets sign up's checks (format, the spam domain setting, a locked
# account's address) and then waits: a link goes to the new address, the account keeps its old
# one until the link is followed (POST /api/user/confirm_email), and the old address hears about
# it. Links are single-use, expire, and are replaced by a newer request.
#
# Uses throwaway members from TestSeed. Adds a domain to "known spam domains" and takes it out
# again at the end.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::SecurityLog qw(SECLOG_EMAIL_CHANGE);
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $stamp = substr( time, -5 ) . int( rand 100 );
my $old_address = "old$stamp\@first$stamp.example.com";
my $member = TestSeed::make_user( $DB, $APP, label => 'conf', password => 'blah', email => $old_address );
my $other  = TestSeed::make_user( $DB, $APP, label => 'conf2', password => 'blah', email => "other$stamp\@example.com" );
my $locked = TestSeed::make_user( $DB, $APP, label => 'conf3', email => "locked$stamp\@example.com" );
plan skip_all => 'could not make members' unless $member && $other && $locked;
my $member_id = $member->{node_id};
my $max_seclog = $DB->sqlSelect( 'COALESCE(MAX(seclog_id), 0)', 'seclog' ) || 0;

my $root = $DB->getNode( 'root', 'user' );
{
    my $l = $DB->getNodeById( $locked->{node_id}, 'force' );
    $l->{acctlock} = $root->{node_id};
    $DB->updateNode( $l, -1 );
}

my $spam_domain = "spam$stamp.example.net";
my $spam_setting = $DB->getNode( 'known spam domains', 'setting' );
my $spam_vars = Everything::getVars($spam_setting) || {};
$spam_vars->{$spam_domain} = 1;
Everything::setVars( $spam_setting, $spam_vars );

sub cookie_for {
    my ($id) = @_;
    my $u = $DB->getNodeById( $id, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
}

sub post {
    my ( $as, $path, $body ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        $path,
        ( $as ? ( Cookie => cookie_for($as) ) : () ),
        'Content-Type' => 'application/json',
        Content        => encode_json( $body || {} ),
    ) );
    return eval { decode_json( $res->content ) } || { http => $res->code };
}

sub change_to {
    my ($address) = @_;
    return post( $member_id, '/api/user/edit', { node_id => $member_id, email => $address, current_password => 'blah' } );
}
sub confirm { my ( $token, $as ) = @_; return post( $as // $member_id, '/api/user/confirm_email', { token => $token } ) }
sub email_now { return $DB->getNodeById( $member_id, 'force' )->{email} // '' }
sub pending_now { return $APP->pending_email_change( $DB->getNodeById( $member_id, 'force' ) ) }

# The newest mail in the dev spool to $address, as { to, subject, body }
sub mail_to {
    my ($address) = @_;
    my $dir = $Everything::Application::DEV_MAIL_SPOOL;
    for my $file ( reverse sort glob("$dir/*.json") ) {
        open( my $fh, '<:raw', $file ) or next;
        my $mail = eval { decode_json( do { local $/; <$fh> } ) } or next;
        return $mail if grep { $_ eq $address } @{ $mail->{to} || [] };
    }
    return;
}
sub token_in { my ($mail) = @_; return ( ( $mail->{body} // '' ) =~ /confirm_email=([0-9a-f]{64})/ )[0] }

sub log_lines {
    return $DB->{dbh}->selectcol_arrayref(
        'SELECT seclog_details FROM seclog WHERE seclog_id > ? AND seclog_event = ? AND seclog_subject = ? ORDER BY seclog_id',
        undef, $max_seclog, SECLOG_EMAIL_CHANGE, $member_id );
}

subtest 'a refused new address changes nothing' => sub {
    for my $case (
        [ 'not-an-address',                   'invalid_email', 'a malformed address' ],
        [ "x$stamp\@$spam_domain",            'email_spam',    'an address at a known spam domain' ],
        [ "LOCKED$stamp\@example.com",        'email_locked',  q{a locked account's address (in any case)} ],
    ) {
        my ( $address, $code, $what ) = @$case;
        my $r = change_to($address);
        ok( !$r->{success}, "$what is refused" );
        is( $r->{code}, $code, "... as $code" );
        ok( length( $r->{error} // '' ), '... with a reason' );
        is( email_now(), $old_address, '... the address is unchanged' );
        ok( !pending_now(), '... and nothing is waiting' );
        ok( !mail_to($address), '... and no mail went to it' );
    }
    my $log = log_lines();
    is( scalar( grep { /^Email change refused \(spam domain \Q$spam_domain\E\)/ } @$log ), 1, 'the spam domain refusal is logged' );
    is( scalar( grep { /^Email change refused \(address of locked user/ } @$log ), 1, 'and the locked address refusal' );
    ok( !grep( { /\Qx$stamp\E\@|\Qlocked$stamp\E\@/i } @$log ), 'by domain, never the full address' );
};

subtest 'a refused address is not checked without the current password' => sub {
    my $r = post( $member_id, '/api/user/edit', { node_id => $member_id, email => "y$stamp\@$spam_domain" } );
    is( $r->{code}, 'current_password_required', 'the password is asked for first' );
};

my $new_address = "new$stamp\@second$stamp.example.org";
my $first_token;
subtest 'an accepted address waits for the link' => sub {
    my $r = change_to($new_address);
    ok( $r->{success}, 'the save succeeds' ) or diag explain $r;
    is( $r->{email_pending}{email}, $new_address, 'and says the new address is waiting' );
    ok( $r->{email_pending}{expiry} > time() + 47 * 3600, '... for 48 hours' );
    is( email_now(), $old_address, 'the account keeps its old address' );
    is( pending_now()->{email}, $new_address, 'with the new one waiting' );

    my $mail = mail_to($new_address);
    ok( $mail, 'a mail went to the new address' );
    like( $mail->{subject}, qr/Confirm your new Everything2 email address/, '... asking to confirm it' );
    $first_token = token_in($mail);
    ok( $first_token, '... with a link carrying a token' );
    like( $mail->{body}, qr{/title/Settings\?confirm_email=}, '... to Settings' );
    my $stored = $DB->getNodeById( $member_id, 'force' )->{validationkey};
    isnt( $stored, $first_token, 'the account stores a hash of the token, not the token' );
    like( log_lines()->[-1], qr/^Email change requested: first\Q$stamp\E\.example\.com -> second\Q$stamp\E\.example\.org; IP: /,
        'the request is logged, by domain' );
};

subtest 'a newer request replaces the waiting one' => sub {
    my $newer = "newer$stamp\@third$stamp.example.org";
    ok( change_to($newer)->{success}, 'asking for another address works' );
    is( pending_now()->{email}, $newer, 'and it is now the one waiting' );
    my $r = confirm($first_token);
    ok( !$r->{success}, 'the first link no longer works' );
    is( $r->{state}, 'invalid', '... it was replaced' );
    is( email_now(), $old_address, '... and the address is unchanged' );

    # Back to the address the rest of the test confirms
    ok( change_to($new_address)->{success}, 'asking for the first address again works' );
    $first_token = token_in( mail_to($new_address) );
};

subtest 'only the member can use their link' => sub {
    my $r = confirm( $first_token, $other->{node_id} );
    ok( !$r->{success}, 'another member following it changes nothing' );
    is( $r->{state}, 'none', '... they have no change waiting' );
    $r = post( undef, '/api/user/confirm_email', { token => $first_token } );
    is( $r->{state}, 'signed_out', 'a guest is asked to sign in' );
    $r = confirm( 'f' x 64 );
    is( $r->{state}, 'invalid', 'a made-up token does not work' );
    is( email_now(), $old_address, 'the address is unchanged' );
};

subtest 'following the link moves the account, once' => sub {
    my $r = confirm($first_token);
    ok( $r->{success}, 'the link works' ) or diag explain $r;
    is( $r->{email}, $new_address, '... for the new address' );
    is( email_now(), $new_address, 'the account has the new address' );
    ok( !pending_now(), 'nothing is waiting any more' );
    is( $DB->getNodeById( $member_id, 'force' )->{validationkey} // '', '', 'and the token hash is gone' );

    my $notice = mail_to($old_address);
    ok( $notice, 'the old address is told' );
    like( $notice->{subject}, qr/email address was changed/, '... that the address changed' );
    unlike( $notice->{body}, qr/\Q$new_address\E/, '... without naming the new address' );
    like( log_lines()->[-1], qr/^Email changed: first\Q$stamp\E\.example\.com -> second\Q$stamp\E\.example\.org \(confirmed\)/,
        'the change is logged' );

    $r = confirm($first_token);
    ok( !$r->{success}, 'the link does not work twice' );
    is( $r->{state}, 'none', '... nothing is waiting' );
};

subtest 'an expired link does not work' => sub {
    my $later = "later$stamp\@fourth$stamp.example.org";
    ok( change_to($later)->{success}, 'another change is asked for' );
    my $token = token_in( mail_to($later) );
    my $u = $DB->getNodeById( $member_id, 'force' );
    my $vars = Everything::getVars($u);
    $vars->{pending_email_expiry} = time() - 60;
    Everything::setVars( $u, $vars );
    ok( !pending_now(), 'an expired change is not shown as waiting' );
    my $r = confirm($token);
    is( $r->{state}, 'expired', 'its link says it expired' );
    is( email_now(), $new_address, 'and the address is unchanged' );
};

subtest 'the address is checked again when the link is followed' => sub {
    my $late_spam = "late$stamp.example.net";
    my $address = "z$stamp\@$late_spam";
    ok( change_to($address)->{success}, 'a change to a domain not yet on the spam list is accepted' );
    my $token = token_in( mail_to($address) );
    my $vars = Everything::getVars($spam_setting);
    $vars->{$late_spam} = 1;
    Everything::setVars( $spam_setting, $vars );
    my $r = confirm($token);
    is( $r->{state}, 'refused', 'after the domain is listed, its link is refused' );
    is( email_now(), $new_address, 'and the address is unchanged' );
    ok( !pending_now(), 'and the change is dropped' );
    delete $vars->{$late_spam};
    Everything::setVars( $spam_setting, $vars );
};

subtest 'a waiting change can be cancelled' => sub {
    my $address = "c$stamp\@fifth$stamp.example.org";
    ok( change_to($address)->{success}, 'a change is asked for' );
    my $token = token_in( mail_to($address) );
    ok( post( $member_id, '/api/user/cancel_email_change' )->{success}, 'cancelling works' );
    ok( !pending_now(), 'nothing is waiting' );
    is( confirm($token)->{state}, 'none', 'and its link does nothing' );
};

subtest 'smaller changes are stored straight away' => sub {
    my $r = change_to( uc $new_address );
    ok( $r->{success}, 'a change of letter case only is saved' );
    ok( !$r->{email_pending}, '... without a confirmation' );
    is( email_now(), uc $new_address, '... straight away' );

    $r = post( $root->{node_id}, '/api/user/edit', { node_id => $member_id, email => "admin$stamp\@sixth$stamp.example.org" } );
    ok( $r->{success}, "an admin setting a member's address is saved" ) or diag explain $r;
    is( email_now(), "admin$stamp\@sixth$stamp.example.org", '... straight away' );
};

subtest 'Settings shows the waiting address' => sub {
    my $address = "s$stamp\@seventh$stamp.example.org";
    ok( change_to($address)->{success}, 'a change is asked for' );
    my $page_node = $DB->getNode( 'Settings', 'superdoc' );
    plan skip_all => 'no Settings node' unless $page_node;
    my $res = $test->request( HTTP::Request::Common::GET(
        "/api/pagestate?node_id=$page_node->{node_id}", Cookie => cookie_for($member_id) ) );
    my $raw = $res->content;
    like( $raw, qr/"pending_email":"\Q$address\E"/, 'the page data carries the waiting address' );
    like( $raw, qr/"email":"\Qadmin$stamp\E\@/, 'next to the current one' );
};

END {
    if ($DB) {
        if ($spam_setting) {
            my $vars = Everything::getVars($spam_setting) || {};
            delete @$vars{ grep { /\Q$stamp\E\.example\.net\z/ } keys %$vars };
            Everything::setVars( $spam_setting, $vars );
        }
        $DB->sqlDelete( 'seclog', 'seclog_id > ' . int($max_seclog) . ' AND seclog_event = ' . SECLOG_EMAIL_CHANGE
              . ' AND seclog_subject = ' . int( $member_id // 0 ) ) if $member_id;
        TestSeed::cleanup($DB);
    }
}

done_testing();
