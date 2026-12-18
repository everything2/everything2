#!/usr/bin/perl
# Email changes are recorded in the security log (#4907).
#
# A member could change their email with nothing to show it happened, so an account could
# activate with one address and switch to another unseen. POST /api/user/edit now writes an
# "Email changes" entry: who made the change, whose account, the old and new domains (never the
# full addresses) and the IP. Only admins see these entries on the Security Monitor.
#
# Uses normaluser26 (pw "blah") and root; normaluser26's address and real name are put back at the
# end and the entries written here are removed.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::SecurityLog qw(SECLOG_EMAIL_CHANGE);

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my ( $member, $admin, $editor ) = map { $DB->getNode( $_, 'user' ) } qw(normaluser26 root genericeditor);
plan skip_all => 'missing test users' unless $member && $admin && $editor;
my $member_id    = $member->{node_id};
my $original     = $member->{email};
my $original_rn  = $member->{realname};
my $max_before   = $DB->sqlSelect( 'COALESCE(MAX(seclog_id), 0)', 'seclog' ) || 0;
my $stamp        = substr( time, -5 ) . int( rand 100 );   # user.email holds 40 characters

sub cookie_for {
    my ($u) = @_;
    $u = $DB->getNodeById( $u->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
}

sub edit {
    my ( $as, $body ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        '/api/user/edit',
        Cookie         => cookie_for($as),
        'Content-Type' => 'application/json',
        Content        => encode_json( { node_id => $member_id, %$body } ),
    ) );
    return eval { decode_json( $res->content ) } || { http => $res->code };
}

# Email-change entries written since the test started, about normaluser26
sub entries {
    return $DB->{dbh}->selectall_arrayref(
        'SELECT seclog_user, seclog_subject, seclog_details FROM seclog'
          . ' WHERE seclog_id > ? AND seclog_event = ? AND seclog_subject = ? ORDER BY seclog_id',
        { Slice => {} }, $max_before, SECLOG_EMAIL_CHANGE, $member_id );
}

sub email_now { return $DB->getNodeById( $member_id, 'force' )->{email} // '' }

# A member's own new address waits for its emailed link (#4908): follow it, as the member
sub confirm_from_mail {
    my ($address) = @_;
    my $dir = $Everything::Application::DEV_MAIL_SPOOL;
    my $token;
    for my $file ( reverse sort glob("$dir/*.json") ) {
        open( my $fh, '<:raw', $file ) or next;
        my $mail = eval { decode_json( do { local $/; <$fh> } ) } or next;
        next unless grep { $_ eq $address } @{ $mail->{to} || [] };
        ($token) = ( $mail->{body} // '' ) =~ /confirm_email=([0-9a-f]{64})/;
        last;
    }
    my $res = $test->request( HTTP::Request::Common::POST(
        '/api/user/confirm_email', Cookie => cookie_for($member), 'Content-Type' => 'application/json',
        Content => encode_json( { token => $token // '' } ) ) );
    return eval { decode_json( $res->content ) } || {};
}

subtest 'a member changing their own email is logged, by domain' => sub {
    my $address = "n$stamp\@f$stamp.example.org";
    my $r = edit( $member, { email => $address, current_password => 'blah' } );
    ok( $r->{success}, 'the change is saved' ) or diag explain $r;
    ok( confirm_from_mail($address)->{success}, 'and confirmed from the new address (#4908)' );
    is( email_now(), $address, 'the account has the new address' );

    my $log = entries();
    is( scalar @$log, 2, 'two entries: the request and the change' );
    is( $log->[-1]{seclog_user},    $member_id, 'made by the member' );
    is( $log->[-1]{seclog_subject}, $member_id, 'about their account' );
    my $old_domain = lc( ( ( $original // '' ) =~ /\@([^@]*)\z/ )[0] // '' );
    $old_domain =~ s/[^a-z0-9.-]//g;
    $old_domain = '(none)' if ( $original // '' ) eq '';
    like( $log->[0]{seclog_details}, qr/^Email change requested: \Q$old_domain\E -> f$stamp\.example\.org; IP: /,
        'the request has the old and new domains and the IP' );
    like( $log->[-1]{seclog_details}, qr/^Email changed: \Q$old_domain\E -> f$stamp\.example\.org \(confirmed\); IP: /,
        'and so does the change' );
    unlike( join( ' ', map { $_->{seclog_details} } @$log ), qr/n$stamp\@/, 'but not the address itself' );
};

subtest 'nothing is logged when the email does not change' => sub {
    my $before = scalar @{ entries() };
    my $r = edit( $member, { email => email_now(), realname => "Real $stamp" } );
    ok( $r->{success}, 'saving the profile with the same address works' );
    is( scalar @{ entries() }, $before, 'and writes no entry' );

    $r = edit( $member, { email => uc( email_now() ), current_password => 'blah' } );
    is( scalar @{ entries() }, $before, 'nor does a change of letter case' );
    edit( $member, { email => lc( email_now() ), current_password => 'blah' } );
};

subtest 'a refused change is not logged' => sub {
    my $before = scalar @{ entries() };
    my $r = edit( $member, { email => "n$stamp\@refused.example.org", current_password => 'wrong' } );
    ok( !$r->{success}, 'a wrong current password is refused' );
    is( scalar @{ entries() }, $before, 'and writes no entry' );
    unlike( email_now(), qr/refused\.example/, 'the address is unchanged' );
};

subtest "an admin changing someone's email is logged as the admin's change" => sub {
    my $before = scalar @{ entries() };
    my $r = edit( $admin, { email => "n$stamp\@by-admin.example.org" } );
    ok( $r->{success}, 'the admin saves it' ) or diag explain $r;
    my $log = entries();
    is( scalar @$log, $before + 1, 'one more entry' );
    is( $log->[-1]{seclog_user},    $admin->{node_id}, 'made by the admin' );
    is( $log->[-1]{seclog_subject}, $member_id,        "about the member's account" );
    like( $log->[-1]{seclog_details}, qr/-> by-admin\.example\.org;/, 'with the new domain' );
};

subtest 'a domain is logged as plain text' => sub {
    # The profile editor refuses such an address now (#4914), but one stored before that still
    # shows up as the old domain when it's changed.
    my $r = edit( $member, { email => "x\@[evil]<b>.example.org", current_password => 'blah' } );
    ok( !$r->{success}, 'an address with markup is refused' );
    my $u = $DB->getNodeById( $member_id, 'force' );
    $u->{email} = "x\@[evil]<b>.example.org";
    $DB->updateNode( $u, -1 );
    $r = edit( $member, { email => "y$stamp\@ok$stamp.example.org", current_password => 'blah' } );
    ok( $r->{success}, 'changing an old address like that is saved' ) or diag explain $r;
    like( entries()->[-1]{seclog_details}, qr/^Email change requested: evilb\.example\.org -> /, 'brackets and markup are dropped' );

    edit( $member, { email => '', current_password => 'blah' } );
    like( entries()->[-1]{seclog_details}, qr/-> \(none\);/, 'clearing the address is logged as (none)' );
};

package RealUserRequest {
    sub new { my ($class, %args) = @_; return bless \%args, $class }
    sub user  { return $_[0]->{user} }
    sub node  { return $_[0]->{node} }
    sub param { my ($self, $name) = @_; return ($self->{params} || {})->{$name} }
}

subtest 'only admins see email changes on the Security Monitor' => sub {
    require Everything::Page::security_monitor;
    my $monitor = $DB->getNode( 'Security Monitor', 'oppressor_superdoc' );
    plan skip_all => 'no Security Monitor node' unless $monitor;
    my $page_node = $APP->node_by_id( $monitor->{node_id} );
    my $page = Everything::Page::security_monitor->new;
    my $view = sub {
        my ( $who, %params ) = @_;
        return $page->buildReactData( RealUserRequest->new(
            user => $APP->node_by_id( $who->{node_id} ), node => $page_node, params => \%params ) );
    };
    my $listed = sub { return grep { $_->{id} == SECLOG_EMAIL_CHANGE } @{ $_[0]->{categories} || [] } };

    ok( !$listed->( $view->($editor) ), 'an editor is not shown the category' );
    ok( !exists $view->( $editor, sectype => SECLOG_EMAIL_CHANGE )->{entries}, 'nor its entries when asking directly' );
    ok( $listed->( $view->($admin) ), 'an admin is' );
    ok( scalar @{ $view->( $admin, sectype => SECLOG_EMAIL_CHANGE )->{entries} || [] }, 'and can open it' );
};

END {
    if ($DB && $member_id) {
        my $u = $DB->getNodeById( $member_id, 'force' );
        if ( $u && ( ( $u->{email} // '' ) ne ( $original // '' ) || ( $u->{realname} // '' ) ne ( $original_rn // '' ) ) ) {
            $u->{email}    = $original;
            $u->{realname} = $original_rn;
            $DB->updateNode( $u, -1 );
        }
        $DB->sqlDelete( 'seclog', 'seclog_id > ' . int($max_before) . ' AND seclog_event = ' . SECLOG_EMAIL_CHANGE
              . ' AND seclog_subject = ' . int($member_id) );
    }
}

done_testing();
