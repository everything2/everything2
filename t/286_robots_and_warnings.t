#!/usr/bin/perl
# Search engines and log noise (#4875):
#   - the missing-node / search results page, and sign-in-only pages served to a guest (a crawler),
#     are noindex; ordinary public pages stay index,follow; the page and /api/pagestate agree;
#   - a legacy non-numeric preference value ("off") doesn't warn on the Settings page;
#   - node_by_id with no id doesn't warn;
#   - a title with a long word (SOUNDEX longer than searchwords' char(10)) can be created, and a
#     sound-alike search finds it.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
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

my $member = TestSeed::make_user( $DB, $APP, label => 'robots', password => 'blah' );
END { TestSeed::cleanup($DB) if $DB }

sub cookie_for {
    my ($who) = @_;
    my $row = $DB->getNodeById( $who->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
}
sub robots {
    my ( $path, $who ) = @_;
    my $res = $test->request( HTTP::Request::Common::GET( $path, $who ? ( Cookie => cookie_for($who) ) : () ) );
    my ($content) = $res->content =~ /<meta name="robots" content="([^"]*)">/;
    return $content // "(no robots tag; HTTP " . $res->code . ")";
}
sub pagestate_robots {
    my ($title) = @_;
    my $node = $DB->getNode( $title, 'superdoc' );
    my $res  = $test->request( HTTP::Request::Common::GET("/api/pagestate?node_id=$node->{node_id}") );
    my $j    = eval { decode_json( $res->content ) } || {};
    return ( $j->{meta} || {} )->{robots} // '(none)';
}

# ---- pages with nothing of their own for a search engine ----
is( robots("/title/No such node here $$"), 'noindex,follow', 'a missing node is noindex' );
is( robots('/node/987654321'),             'noindex,follow', 'and so is a missing node id' );
for my $title ( 'Message Inbox', 'Message Outbox', 'Settings', 'Drafts', 'Create Category', 'E2 Penny Jar' ) {
    is( robots( '/title/' . uri_escape_utf8($title) ), 'noindex,follow', "$title is noindex for a guest" );
}
is( pagestate_robots('Message Inbox'), 'noindex,follow', '  and /api/pagestate says the same' );

# ---- ordinary pages are unchanged ----
is( robots('/title/Display%20Categories'), 'index,follow', 'a public page stays index,follow' );
is( pagestate_robots('Display Categories'), 'index,follow', '  in /api/pagestate too' );
is( robots( '/title/Message%20Inbox', $member ), 'index,follow', 'a signed-in member gets the usual tag on Message Inbox' );

# ---- log noise ----
# A request installs the app's own warning handler, so these are checked directly.
my $row  = $DB->getNodeById( $member->{node_id}, 'force' );
my $vars = $APP->getVars($row);
$vars->{HideNewWriteups} = 'off';
Everything::setVars( $row, $vars );
$DB->updateNode( $row, -1 );
my $settings = $DB->getNode( 'Settings', 'superdoc' );
my $res = $test->request( HTTP::Request::Common::GET( "/api/pagestate?node_id=$settings->{node_id}", Cookie => cookie_for($member) ) );
my $prefs = ( ( eval { decode_json( $res->content ) } || {} )->{contentData} || {} )->{advancedPreferences} || {};
is( $prefs->{HideNewWriteups}, 0, 'a legacy "off" preference reads as 0 on Settings' );

my @warnings;
$SIG{__WARN__} = sub { push @warnings, $_[0] };
require Everything::Page::settings;
my $flag = eval { Everything::Page::settings::_flag('off') };
is( $flag, 0, 'Settings reads "off" as 0' );
is( Everything::Page::settings::_flag('1'), 1, '  and "1" as 1' ) if defined $flag;
$APP->node_by_id(undef);
is_deeply( \@warnings, [], 'neither warns' ) or diag explain \@warnings;
$SIG{__WARN__} = 'DEFAULT';

# ---- search words for long words ----
{
    my $word = 'mxpknpjnqrstvbk';
    my $len  = $DB->sqlSelect( "LENGTH(SOUNDEX('$word'))" );
    cmp_ok( $len, '>', 10, "SOUNDEX('$word') is longer than the column ($len)" );
    my $title = "Soundex check $word $$";
    my $root  = $DB->getNode( 'root', 'user' );
    my $id    = eval { $DB->insertNode( $title, 'e2node', $root, {}, 1 ) };
    ok( $id, 'a node with that word in its title is created' ) or diag $@;
    if ($id) {
        my $found = $APP->searchNodeName( "Soundex check ${word}a", ['e2node'], 1 ) || [];
        ok( ( grep { $_->{node_id} == $id } @$found ), '  and a sound-alike search finds it' );
        $DB->sqlDelete( 'searchwords', "node_id=$id" );
        $DB->nukeNode( $DB->getNodeById( $id, 'force' ), -1, 0, 1 );
    }
}

done_testing();
