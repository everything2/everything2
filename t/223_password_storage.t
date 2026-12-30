#!/usr/bin/perl -w
#
# How passwords are stored (Everything::Password): the rules, signing in through the app (form and cookie)
# for every form, and password reset.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $LEGACY = Everything::Password::LEGACY_PREFIX();
my $NONE   = Everything::Password::NO_PASSWORD();
my $stamp  = time() . $$;
my @created;

# (passwd, salt) of a password from before there were salts, as they were all converted in November 2026
sub legacy { my ($stored) = @_; my $salt = Everything::Password::new_salt(); return ( $LEGACY . Everything::Password::hash( $stored, $salt ), $salt ) }

# A throwaway user stored in a given form.
sub make_user {
    my ( $tag, $passwd, $salt ) = @_;
    my $title = "pwtest_${tag}_$stamp";
    my $id = $DB->insertNode( $title, 'user', -1, {} ) or die "could not create $title";
    push @created, $id;
    $DB->{dbh}->do( 'UPDATE user SET passwd = ?, salt = ?, acctlock = 0 WHERE user_id = ?', undef, $passwd, $salt, $id );
    $DB->{dbh}->do( 'UPDATE node SET author_user = ? WHERE node_id = ?', undef, $id, $id );    # users author themselves (sign_up)
    $APP->node_by_id($id)->cache_refresh;
    return { id => $id, title => $title };
}

sub stored { my ($u) = @_; return $DB->{dbh}->selectrow_hashref( 'SELECT passwd, salt FROM user WHERE user_id = ?', undef, $u->{id} ) }

sub form_login {
    my ( $u, $password ) = @_;
    my $res = $test->request( HTTP::Request::Common::POST( '/api/sessions/create',
        'Content-Type' => 'application/json', Content => encode_json( { username => $u->{title}, passwd => $password } ) ) );
    my $json = eval { decode_json( $res->content ) } || {};
    my ($cookie) = map { /^([^;]+)/ } grep { /^\Q$Everything::CONF->{cookiepass}\E=/ } $res->header('Set-Cookie');
    return ( ( $json->{user} && $json->{user}{title} // '' ) eq $u->{title} ? 1 : 0, $cookie );
}

sub cookie_login {
    my ( $u, $cookie_pass, $raw ) = @_;
    my $cookie = $raw // ( $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$cookie_pass") );
    my $res = $test->request( HTTP::Request::Common::GET( '/api/sessions', Cookie => $cookie ) );
    my $json = eval { decode_json( $res->content ) } || {};
    return ( ( $json->{user} && $json->{user}{title} // '' ) eq $u->{title} ) ? 1 : 0;
}

# ---- the rules ---------------------------------------------------------------------------------
{
    my ( $hash, $salt ) = Everything::Password::create('correct horse');
    my %u = (
        hashed   => { passwd => $hash, salt => $salt },
        empty    => { passwd => '', salt => undef },
        null     => { passwd => undef, salt => undef },
        marker   => { passwd => $NONE, salt => Everything::Password::new_salt() },
        unsalted => { passwd => 'abc123', salt => undef },
        no_salt  => { passwd => 'abc123', salt => '' },
        pending  => { passwd => 'sometoken|1999999999', salt => Everything::Password::new_salt() },
    );
    is( Everything::Password::form( $u{hashed} ),  'hashed', 'hashed' );
    is( Everything::Password::form( $u{$_} ), 'none', "$_: no password" ) for qw(empty null marker unsalted no_salt);
    is( Everything::Password::form( $u{pending} ), 'hashed', 'awaiting activation reads as hashed' );

    ok( Everything::Password::matches( $u{hashed}, 'correct horse' ),          'hashed: right password' );
    ok( !Everything::Password::matches( $u{hashed}, 'correct horsf' ),         'hashed: wrong password' );
    ok( !Everything::Password::matches( $u{pending}, 'sometoken|1999999999' ), 'awaiting activation: nothing matches' );
    my $member = $DB->getNode( 'normaluser1', 'user' );
    for my $k (qw(empty null marker unsalted no_salt)) {
        ok( !Everything::Password::matches( $u{$k}, $_ ), "$k: '$_' does not match" ) for ( '', 'x', 'abc123', $NONE, '!no-passw' );
        ok( !$APP->get_blessed_node( { %$member, %{ $u{$k} } } )->password_cookie_matches($_), "$k: cookie '$_' does not match" ) for ( '', 'x', 'abc123', $NONE );
    }

    # The old ones: the first 10 characters are what counted
    for my $old ( 'abc123', 'abcdefghij', 'abcdefghijklm' ) {
        my ( $p, $s ) = legacy($old);
        my $m = { passwd => $p, salt => $s };
        is( Everything::Password::form($m), 'legacy', "'$old': the legacy form" );
        ok( Everything::Password::matches( $m, $old ), '... which it works for' );
        ok( !Everything::Password::matches( $m, $_ ), "... and '$_' does not" ) for ( 'wrong', substr( $old, 0, -1 ) );
        ok( Everything::Password::is_old_form($m), '... to be stored afresh' );
    }
    my ( $tenth, $its_salt ) = legacy('abcdefghij');
    ok( Everything::Password::matches( { passwd => $tenth, salt => $its_salt }, 'abcdefghijXYZ' ), 'typed longer than the 10' );
    ok( !Everything::Password::is_old_form( $u{$_} ), "$_: nothing to do" ) for qw(hashed marker pending);
}

# ---- passwords beyond Latin-1 --------------------------------------------------------------------
{
    my $salt = Everything::Password::new_salt();
    my $wide = "\x{65E5}\x{672C}\x{8A9E}-pass-\x{1F600}";    # CJK + emoji
    my $hash = eval { Everything::Password::hash( $wide, $salt ) };
    ok( defined $hash && length $hash, 'a password with characters above U+00FF hashes' ) or diag $@;
    is( Everything::Password::hash( $wide, $salt ), $hash, 'consistently' );

    # Existing hashes are unchanged: ASCII and Latin-1 hash exactly as plain crypt() always did.
    for my $pw ( 'plain-ascii-1', "caf\x{E9}-cr\x{E8}me", "na\x{EF}ve" ) {
        my $old = crypt( $pw, $salt );
        $old =~ s/^.*\$//;
        is( Everything::Password::hash( $pw, $salt ), $old, "unchanged hash for '$pw'" );
    }

    my ( $h, $s ) = Everything::Password::create($wide);
    ok( Everything::Password::matches( { passwd => $h, salt => $s }, $wide ), 'set and checked with such a password' );
    ok( !Everything::Password::matches( { passwd => $h, salt => $s }, "\x{65E5}\x{672C}" ), 'and a different one does not match' );

    my ( $lp, $ls ) = legacy("\x{4F60}\x{597D}pw12");
    ok( Everything::Password::matches( { passwd => $lp, salt => $ls }, "\x{4F60}\x{597D}pw12" ), 'and an old one' );

    my $token = eval { Everything::Password::link_token( $salt, $wide, 'reset', time() + 600 ) };
    ok( defined $token && length $token, 'a reset token for such a password works' );
}

# ---- login through the app ----------------------------------------------------------------------
{
    my $u = make_user( 'hashed', Everything::Password::create('normal-pass-1') );
    my $before = stored($u);
    my ( $ok, $cookie ) = form_login( $u, 'normal-pass-1' );
    ok( $ok, 'a normal account logs in' );
    ok( $cookie && cookie_login( $u, undef, $cookie ), 'and its cookie works' );
    ok( !( form_login( $u, 'normal-pass-2' ) )[0], 'a wrong password does not' );
    is_deeply( stored($u), $before, 'and nothing is rewritten' );
}

for my $case (
    [ 'short',  'pa55wd',     'pa55wd' ],
    [ 'ten',    'abcdefghij', 'abcdefghijKLMNOP' ],    # typed longer than the 10 stored characters
    [ 'wide',   "\x{4F60}\x{597D}pw12", "\x{4F60}\x{597D}pw12" ],    # beyond Latin-1
) {
    my ( $tag, $stored_plain, $typed ) = @$case;

    my $old = make_user( "old_$tag", legacy($stored_plain) );
    my ($ok) = form_login( $old, $typed );
    ok( $ok, "old ($tag): signs in with what worked before" );
    is( Everything::Password::form( stored($old) ), 'hashed', "old ($tag): upgraded to a normal hash on login" );
    ok( ( form_login( $old, $typed ) )[0], "old ($tag): the full password works afterwards" );
    if ( length($typed) > 10 ) {
        ok( !( form_login( $old, substr( $typed, 0, 10 ) ) )[0], "old ($tag): and only the full password, once upgraded" );
    }
}

{
    # Many old accounts carry a zero lasttime. Logging in (which upgrades the password)
    # and resetting must work for them under dev's strict sql_mode too.
    my $u = make_user( 'zero_lasttime', legacy('olduser1') );
    my ($mode) = $DB->{dbh}->selectrow_array('SELECT @@SESSION.sql_mode');
    $DB->{dbh}->do(q{SET SESSION sql_mode = ''});
    $DB->{dbh}->do( q{UPDATE user SET lasttime = '0000-00-00 00:00:00' WHERE user_id = ?}, undef, $u->{id} );
    $DB->{dbh}->do( 'SET SESSION sql_mode = ?', undef, $mode );
    $APP->node_by_id( $u->{id} )->cache_refresh;
    ok( ( form_login( $u, 'olduser1' ) )[0], 'an old account with a zero lasttime logs in' );
    is( Everything::Password::form( stored($u) ), 'hashed', 'and its password is upgraded' );

    my $node = $DB->getNodeById( $u->{id}, 'force' );
    my $expiry = time() + 600;
    my $token = Everything::Password::link_token($node->{salt}, 'reset-pass-2', 'reset', $expiry );
    ok( $APP->get_blessed_node($node)->use_password_link( 'reset', $expiry, 'reset-pass-2', $token ), 'and it can reset its password' );
    $APP->node_by_id( $u->{id} )->cache_refresh;
    ok( ( form_login( $u, 'reset-pass-2' ) )[0], 'and log in with the new one' );
}

{
    # Changing a password writes only the password: a stale cached copy of the user must not
    # overwrite fresher columns in the database.
    my $u = make_user( 'stale', Everything::Password::create('first-pass-1') );
    my $cached = $DB->getNodeById( $u->{id} );
    $DB->{dbh}->do( 'UPDATE user SET realname = ? WHERE user_id = ?', undef, 'Changed Elsewhere', $u->{id} );
    ok( $APP->get_blessed_node($cached)->change_password('second-pass-2'), 'changing it succeeds' );
    is( $DB->sqlSelect( 'realname', 'user', "user_id = $u->{id}" ), 'Changed Elsewhere', 'and leaves the other columns alone' );
    ok( ( form_login( $u, 'second-pass-2' ) )[0], 'and the new password works' );
}

for my $case ( [ 'empty', '' ], [ 'null', undef ], [ 'marker', $NONE ], [ 'unsalted', 'anything' ] ) {
    my ( $tag, $passwd ) = @$case;
    my $u = make_user( "nopw_$tag", $passwd, $tag eq 'marker' ? Everything::Password::new_salt() : undef );
    ok( !cookie_login( $u, $_ ), "no password ($tag): cookie '$_' does not log in" ) for ( 'anything', 'x', $NONE );
    ok( !( form_login( $u, $_ ) )[0], "no password ($tag): password '$_' does not log in" ) for ( 'anything', $NONE );
    is( stored($u)->{passwd}, $passwd, "no password ($tag): and nothing is rewritten" );
}

{
    my $u = make_user( 'pending', 'sometoken|1999999999', Everything::Password::new_salt() );
    ok( !( form_login( $u, 'sometoken|1999999999' ) )[0], 'awaiting activation: no login' );
    ok( !cookie_login( $u, 'sometoken|1999999999' ), 'awaiting activation: no cookie login' );
}

# ---- password reset ---------------------------------------------------------------------------------
{
    # A no-password account (any form) can still be recovered by a reset.
    my $u = make_user( 'reset_none', '', undef );
    $DB->{dbh}->do( q{UPDATE user SET lasttime = '2004-02-29 08:00:00' WHERE user_id = ?}, undef, $u->{id} );
    $APP->node_by_id( $u->{id} )->cache_refresh;
    my $res = $test->request( HTTP::Request::Common::POST( '/api/password/reset-request',
        'Content-Type' => 'application/json',
        Content => encode_json( { who => $u->{title}, password => 'brand-new-pass', passwordConfirm => 'brand-new-pass' } ) ) );
    my $row = stored($u);
    is( $row->{passwd}, $NONE, 'reset request on a no-password account stores the marker, not a hash of it' );
    is( scalar $DB->{dbh}->selectrow_array( 'SELECT CAST(lasttime AS CHAR) FROM user WHERE user_id = ?', undef, $u->{id} ),
        '2004-02-29 08:00:00', 'and leaves its last-seen time alone' );
    ok( length( $row->{salt} // '' ), 'and gives it a salt' );
    ok( !( form_login( $u, $NONE ) )[0], 'the marker does not work as a password' );

    my $node = $DB->getNodeById( $u->{id}, 'force' );
    my $expiry = time() + 600;
    my $token = Everything::Password::link_token($node->{salt}, 'brand-new-pass', 'reset', $expiry );
    ok( $APP->get_blessed_node($node)->use_password_link( 'reset', $expiry, 'brand-new-pass', $token ), 'the reset link works' );
    $APP->node_by_id( $u->{id} )->cache_refresh;
    ok( ( form_login( $u, 'brand-new-pass' ) )[0], 'and the account can log in with its new password' );
}

{
    my $guest = $DB->getNodeById( $Everything::CONF->guest_user );
    my %before = %{ stored( { id => $guest->{node_id} } ) };
    my $res = $test->request( HTTP::Request::Common::POST( '/api/password/reset-request',
        'Content-Type' => 'application/json',
        Content => encode_json( { who => $guest->{title}, password => 'take-over-1', passwordConfirm => 'take-over-1' } ) ) );
    my $json = eval { decode_json( $res->content ) } || {};
    ok( !$json->{success}, 'a password reset for Guest User is refused' );
    is_deeply( stored( { id => $guest->{node_id} } ), \%before, 'and Guest User is unchanged' );
}

my $root = $DB->getNode( 'root', 'user' );
$DB->nukeNode( $DB->getNodeById($_), $root ) for grep { $DB->getNodeById($_) } reverse @created;
$DB->{dbh}->do( 'DELETE FROM version WHERE version_id = ?', undef, $_ ) for @created;

done_testing();
