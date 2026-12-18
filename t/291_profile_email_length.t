#!/usr/bin/perl
# The profile editor stores a whole email address, or says why it can't (#4914).
#
# user.email held 40 characters; prod cut longer addresses off silently (dev refused them with
# an error), so later mail went nowhere. It now holds 254, the most SMTP delivers, and
# POST /api/user/edit refuses a new address that's too long or malformed, and a real name
# longer than user.realname holds. An address already stored that no longer passes doesn't
# block saving other fields.
#
# Uses a throwaway member from TestSeed, removed at the end.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $stamp  = substr( time, -5 ) . int( rand 100 );
my $member = TestSeed::make_user( $DB, $APP, label => 'mail', password => 'blah', email => "old$stamp\@example.com" );
plan skip_all => 'could not make a member' unless $member;
my $member_id = $member->{node_id};

sub cookie_for {
    my $u = $DB->getNodeById( $member_id, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
}

sub edit {
    my ($body) = @_;
    my $res = $test->request( HTTP::Request::Common::POST(
        '/api/user/edit',
        Cookie         => cookie_for(),
        'Content-Type' => 'application/json',
        Content        => encode_json( { node_id => $member_id, %$body } ),
    ) );
    return eval { decode_json( $res->content ) } || { http => $res->code };
}

sub stored { return $DB->getNodeById( $member_id, 'force' )->{ $_[0] } // '' }

# A member's own new address waits for its emailed link (#4908): follow it, as the member
sub confirm_from_mail {
    my ($address) = @_;
    my $token;
    for my $file ( reverse sort glob("$Everything::Application::DEV_MAIL_SPOOL/*.json") ) {
        open( my $fh, '<:raw', $file ) or next;
        my $mail = eval { decode_json( do { local $/; <$fh> } ) } or next;
        next unless grep { $_ eq $address } @{ $mail->{to} || [] };
        ($token) = ( $mail->{body} // '' ) =~ /confirm_email=([0-9a-f]{64})/;
        last;
    }
    my $res = $test->request( HTTP::Request::Common::POST(
        '/api/user/confirm_email', Cookie => cookie_for(), 'Content-Type' => 'application/json',
        Content => encode_json( { token => $token // '' } ) ) );
    return eval { decode_json( $res->content ) } || {};
}

# A valid address of exactly $len characters
sub address {
    my ($len) = @_;
    my $tail = "\@p$stamp.example.org";
    return 'p' . $stamp . ( 'x' x ( $len - length($tail) - length($stamp) - 1 ) ) . $tail;
}

subtest 'a long address is stored whole' => sub {
    my $long = address(254);
    is( length $long, 254, 'the address is 254 characters' );
    my $r = edit( { email => $long, current_password => 'blah' } );
    ok( $r->{success}, 'the change is saved' ) or diag explain $r;
    is( $r->{email_pending}{email}, $long, 'and waits for confirmation with the whole address (#4908)' );
    my $confirmed = confirm_from_mail($long);
    ok( $confirmed->{success}, 'following the emailed link confirms it' ) or diag explain $confirmed;
    is( stored('email'), $long, 'and the account has the whole address' );
};

subtest 'an address that is too long is refused, not cut off' => sub {
    my $before = stored('email');
    my $r = edit( { email => address(255), current_password => 'blah' } );
    ok( !$r->{success}, 'a 255-character address is refused' );
    is( $r->{code}, 'invalid_email', '... as an invalid email' );
    like( $r->{error}, qr/at most 254 characters/, '... saying the limit' );
    is( stored('email'), $before, '... and the address is unchanged' );
};

subtest 'a malformed address is refused' => sub {
    my $before = stored('email');
    for my $bad ( 'not-an-address', "x$stamp\@nodot", "x$stamp\@ex.com\n" ) {
        my $r = edit( { email => $bad, current_password => 'blah' } );
        ok( !$r->{success}, "'" . ( $bad =~ s/\n/\\n/r ) . "' is refused" );
        is( $r->{code}, 'invalid_email', '... as an invalid email' );
    }
    is( stored('email'), $before, 'and the address is unchanged' );
};

subtest 'a real name longer than the column is refused' => sub {
    my $r = edit( { realname => 'r' x 41 } );
    ok( !$r->{success}, '41 characters is refused' );
    is( $r->{code}, 'realname_too_long', '... as too long' );
    like( $r->{error}, qr/at most 40 characters/, '... saying the limit' );
    is( stored('realname'), '', '... and nothing is saved' );

    $r = edit( { realname => 'r' x 40 } );
    ok( $r->{success}, '40 characters is saved' ) or diag explain $r;
    is( stored('realname'), 'r' x 40, '... whole' );
};

subtest 'an old address that no longer passes does not block other edits' => sub {
    # The way prod cut addresses off at 40 characters
    my $u = $DB->getNodeById( $member_id, 'force' );
    $u->{email} = "cutoff$stamp\@ma";
    $DB->updateNode( $u, -1 );
    my $r = edit( { email => "cutoff$stamp\@ma", realname => "Name $stamp" } );
    ok( $r->{success}, 'saving the profile with the old address unchanged works' ) or diag explain $r;
    is( stored('realname'), "Name $stamp", '... and saves the other fields' );

    $r = edit( { email => '', current_password => 'blah' } );
    ok( $r->{success}, 'clearing the address works' ) or diag explain $r;
    is( stored('email'), '', '... and leaves it empty' );
};

END { TestSeed::cleanup($DB) if $DB }

done_testing();
