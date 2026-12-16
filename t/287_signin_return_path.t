#!/usr/bin/perl
# Signed-out visitors (#4895): a page that needs a signed-in member sends a guest to the login page
# with ?return=<the page>, and the return path is only ever a path on this site.
#   - Everything::ReturnPath accepts local paths and rejects anything a browser could read as
#     another site (schemes, //host, /\host, backslashes, control characters, encoded forms);
#   - every members-only page answers a guest with a 302 to login?return=<that page>, on a page
#     render and through /api/pagestate (login_required + the redirect, never the page data);
#   - members still get the page;
#   - search engines: Permission Denied is noindex, the login page's canonical ignores ?return=.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::ReturnPath;
use TestSeed;

initEverything 'everything';

# ---- the return-path rules ----
my $sanitize = \&Everything::ReturnPath::sanitize;
for my $ok (
    '/',
    '/title/Message%20Inbox',
    '/node/superdoc/Noding%20speedometer?speedyuser=root&clocknodes=50',
    '/node/123#replies',
    '/user/caf%C3%A9',
    '/title/C%3A%5Cpath',    # an encoded backslash inside a title is just part of the title
    )
{
    is( scalar $sanitize->($ok), $ok, "accepts $ok" );
}
for my $bad (
    undef, '', 'title/Message', 'http://example.com/', 'https://example.com/x', 'javascript:alert(1)',
    '//example.com', '///example.com', '/\\example.com', '\\\\example.com', '/a\\b',
    '/%2F/example.com', '/%2f%2fexample.com', '/%5Cexample.com', '/%252F%252Fexample.com',
    "/\t/example.com", "/\n/example.com", "/\x00", '/%09/example.com', '/%0d%0aSet-Cookie:x=1',
    ' /title/x', '/' . ( 'x' x 3000 ),
    )
{
    my $label = defined $bad ? $bad : 'undef';
    $label =~ s/([\x00-\x1f])/sprintf('\\x%02x', ord $1)/ge;
    $label = substr( $label, 0, 40 ) . '...' if length $label > 40;
    is( scalar $sanitize->($bad), undef, "rejects $label" );
}
is( Everything::ReturnPath::login_url( '/node/superdoc/login', '/title/Message%20Inbox?x=1&y=2' ),
    '/node/superdoc/login?return=/title/Message%2520Inbox%3Fx%3D1%26y%3D2',
    'the login address carries the return path, encoded once' );
is( Everything::ReturnPath::login_url( '/node/superdoc/login', '//example.com' ),
    '/node/superdoc/login', '  and drops one that is not safe' );

# ---- the pages ----
my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $member = TestSeed::make_user( $DB, $APP, label => 'returnpath', password => 'blah' );
END { TestSeed::cleanup($DB) if $DB }

sub cookie_for {
    my ($who) = @_;
    my $row = $DB->getNodeById( $who->{node_id}, 'force' );
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
}
sub get {
    my ( $path, $who ) = @_;
    return $test->request( HTTP::Request::Common::GET( $path, $who ? ( Cookie => cookie_for($who) ) : () ) );
}
sub page_path {
    my ( $title, $type ) = @_;
    return '/node/' . uri_escape_utf8($type) . '/' . uri_escape_utf8($title);
}

my $login = $Everything::CONF->login_location;
my %members_only = (
    'Blind Voting Booth'            => 'superdoc',
    'Create Category'               => 'superdoc',
    'Drafts'                        => 'superdoc',
    'Drafts for review'             => 'superdoc',
    'E2 Editor Beta'                => 'superdoc',
    'E2 Penny Jar'                  => 'superdoc',
    'Everything Poll Creator'       => 'superdoc',
    'Message Inbox'                 => 'superdoc',
    'Message Outbox'                => 'superdoc',
    'My Recent Writeups'            => 'superdoc',
    'Random nodeshells'             => 'superdoc',
    'Settings'                      => 'superdoc',
    'Old Writeup Settings'          => 'superdoc',
    'show user vars'                => 'superdoc',
    'Style Defacer'                 => 'superdocnolinks',
    'Create Room'                   => 'superdoc',
    'Your Gravatar'                 => 'superdoc',
    'Wheel of Surprise'             => 'superdoc',
    'Voting Oracle'                 => 'superdoc',
    'The Catwalk'                   => 'superdoc',
    'My Achievements'               => 'superdoc',
    'go outside'                    => 'superdocnolinks',
    'Decloaker'                     => 'superdoc',
    'Site Trajectory'               => 'superdoc',
    'Site Trajectory 2'             => 'superdoc',
    'Noding speedometer'            => 'superdoc',
    'Create a Registry'             => 'superdoc',
    'Everything Document Directory' => 'superdoc',
    'The Registries'                => 'superdoc',
    'Registry Information'          => 'superdoc',
    'Recent Registry Entries'       => 'superdoc',
    'My Big Writeup List'           => 'superdoc',
    'Usergroup discussions'         => 'superdoc',
    'usergroup message archive'     => 'superdoc',
    'Between the Cracks'            => 'superdoc',
);

for my $title ( sort keys %members_only ) {
    my $path = page_path( $title, $members_only{$title} );
    my $res  = get($path);
    is( $res->code . ' ' . ( $res->header('Location') // '' ),
        "302 $login?return=" . ( $path =~ s/%/%25/gr ),
        "a guest opening $title goes to the login page, which will bring them back" );
}

# Query strings come along.
{
    my $path = '/node/superdoc/Noding%20speedometer?speedyuser=root&clocknodes=50';
    my $res  = get($path);
    is( $res->header('Location'),
        "$login?return=/node/superdoc/Noding%2520speedometer%3Fspeedyuser%3Droot%26clocknodes%3D50",
        'the return path keeps the query string' );
}

# Staff-only node types turn a guest away before the page is asked: Permission Denied, noindex.
for my $title ( 'viewvars', 'Everything Publication Directory' ) {
    my $node = $DB->getNode( $title, $title eq 'viewvars' ? 'restricted_superdoc' : 'oppressor_superdoc' );
    my $res  = get("/node/$node->{node_id}");
    my ($robots) = $res->content =~ /<meta name="robots" content="([^"]*)">/;
    is( $res->code . ' ' . ( $robots // '' ), '200 noindex,follow', "a guest opening $title gets a noindex Permission Denied" );
}

# Members get the pages.
for my $title ( 'Message Inbox', 'Noding speedometer', 'Settings' ) {
    my $res = get( page_path( $title, 'superdoc' ), $member );
    is( $res->code, 200, "a signed-in member gets $title" );
}

# ---- /api/pagestate ----
{
    my $node = $DB->getNode( 'Message Inbox', 'superdoc' );
    my $res  = get("/api/pagestate?node_id=$node->{node_id}");
    my $j    = eval { decode_json( $res->content ) } || {};
    is( $res->code, 200, 'pagestate answers a guest with 200' );
    is( $j->{login_required}, 1, '  login_required' );
    is( $j->{redirect}, "$login?return=/node/$node->{node_id}", '  and the login address with the page to come back to' );
    ok( !exists $j->{contentData}, '  and no page data' );

    my $mine = eval { decode_json( get( "/api/pagestate?node_id=$node->{node_id}", $member )->content ) } || {};
    is( ( $mine->{contentData} || {} )->{type}, 'message_inbox', 'a member gets the page data' );
    ok( !$mine->{login_required}, '  with no login_required' );

    my $pd = eval { decode_json( get( "/api/pagestate?node_id=" . $DB->getNode( 'viewvars', 'restricted_superdoc' )->{node_id} )->content ) } || {};
    ok( !$pd->{login_required}, 'a staff-only page is not a sign-in prompt' );
}

# The page data is never built for a guest, even on paths that skip the controller.
{
    require Everything::Request;
    my $guest = $APP->node_by_id( $Everything::CONF->guest_user );
    my $node  = $APP->node_by_name( 'Message Inbox', 'superdoc' );
    my $req   = Everything::Request->new( user => $guest, node => $node );
    my $e2    = $APP->buildNodeInfoStructure( $node->NODEDATA, $guest->NODEDATA, {}, undef, $req, { skip_guest_cache => 1 } );
    is_deeply( [ sort keys %{ $e2->{contentData} || {} } ], ['type'], 'buildNodeInfoStructure builds no inbox data for a guest' );
}

# ---- the login page ----
{
    my $res = get("$login?return=/title/Message%2520Inbox");
    is( $res->code, 200, 'the login page renders with a return path' );
    my ($canonical) = $res->content =~ /<link rel="canonical" href="([^"]*)"/;
    unlike( $canonical // '', qr/return/, '  and its canonical address leaves the return path out' );
    like( $canonical // '', qr{/login\z}i, '  (it is the plain login page)' );
}

done_testing();
