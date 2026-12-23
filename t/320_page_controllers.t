#!/usr/bin/perl
# How the page controllers render and refuse (#4775, #4776).
#   - one place builds a page: Everything::Controller::render_react_page;
#   - a controller that turns someone away answers with a redirect or the plain page, never an error;
#   - the pure gates with a security role let in the same people on the page, its xml view and
#     /api/pagestate, and never send the role to the browser.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::PureGatePage;
use Everything::Request;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my %people = (
    guest     => undef,
    member    => 'normaluser1',
    chanop    => 'genericchanop',
    developer => 'genericdev',
    editor    => 'genericeditor',
    admin     => 'root',
);
my $denied = $Everything::CONF->permission_denied;
my $login  = $Everything::CONF->login_location;

sub get {
    my ( $path, $who ) = @_;
    my @cookie;
    if ( my $name = $people{$who} ) {
        my $user = $DB->getNode( $name, 'user' );
        @cookie = ( Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$user->{title}|$user->{passwd}") );
    }
    return $test->request( HTTP::Request::Common::GET( $path, @cookie ) );
}

# The page data inlined in a rendered page, or in the pagestate answer.
sub page_data {
    my ($res) = @_;
    my ($json) = $res->content =~ m{<script id="nodeinfojson"[^>]*>\s*e2 = (.*?);?\s*</script>}s;
    return $json ? JSON->new->utf8->decode($json) : {};
}
sub pagestate { return JSON->new->utf8->decode( get(@_)->content ) }

sub node_id {
    my ( $title, $type ) = @_;
    my $node = $DB->getNode( $title, $type ) or BAIL_OUT("no $type '$title' in this database");
    return $node->{node_id};
}

# ---- one place builds a page ----
{
    my @builders;
    for my $file ( '/var/everything/ecore/Everything/Controller.pm', glob '/var/everything/ecore/Everything/Controller/*.pm' ) {
        open my $fh, '<', $file or die "$file: $!";
        my $source = do { local $/; <$fh> };
        push @builders, $file =~ s{.*/Everything/}{}r for $source =~ /->(?:buildNodeInfoStructure|layout)\(/g;
    }
    is_deeply( \@builders, [ 'Controller.pm', 'Controller.pm' ],
        'only Controller.pm builds the page data and the shell around it, once each' );
}

# ---- turning people away ----
{
    my $user = node_id( 'normaluser1', 'user' );
    for my $who (qw(guest member editor)) {
        my $res = get( "/?node_id=$user&displaytype=editvars", $who );
        is( $res->code . ' ' . ( $res->header('Location') // '' ), "302 /node/$denied", "editvars: $who gets Permission Denied" );
        my $page = pagestate( "/api/pagestate?node_id=$user&displaytype=editvars", $who );
        is( $page->{success}, 0, "  and pagestate refuses" );
        ok( !$page->{contentData}, '  with no page data' );
    }
    is( page_data( get( "/?node_id=$user&displaytype=editvars", 'admin' ) )->{contentData}{type}, 'user_editvars', 'editvars: admin gets the editor' );
}
{
    my $nodelet = node_id( 'Chatterbox', 'nodelet' );
    is( get( "/node/$nodelet", 'guest' )->header('Location'), "$login?return=/node/$nodelet",
        'a nodelet page sends a guest to sign in and back' );
    is( pagestate( "/api/pagestate?node_id=$nodelet", 'guest' )->{login_required}, 1, '  and pagestate says so' );
    is( page_data( get( "/node/$nodelet", 'member' ) )->{contentData}{type}, 'nodelet', '  a member sees it' );
}
{
    my $type = $DB->getType('writeup')->{node_id};
    my $author = node_id( 'normaluser1', 'user' );
    my $writeup = $DB->sqlSelect( 'node_id', 'node JOIN writeup ON writeup_id = node_id',
        "type_nodetype = $type AND author_user = $author AND parent_e2node > 0", 'ORDER BY node_id LIMIT 1' );
    # The page path turns away anyone who can't update the node before the controller runs;
    # /api/pagestate asks the controller.
    for my $case ( [ guest => 0 ], [ chanop => 0 ], [ member => 1 ], [ editor => 1 ] ) {
        my ( $who, $edits ) = @$case;
        my $content = pagestate( "/api/pagestate?node_id=$writeup&displaytype=edit", $who )->{contentData} || {};
        is( $content->{type}, 'writeup', "writeup edit view: $who gets the writeup" );
        is( $content->{start_in_edit_mode} ? 1 : 0, $edits, $edits ? '  open for editing' : '  to read' );
    }
}

# ---- pure gates with a security role ----
# Every role lets in who it says, and a name that isn't a role lets in no one.
{
    my %lets_in = (
        Permissive       => [qw(admin chanop developer editor guest member)],
        NoGuest          => [qw(admin chanop developer editor member)],
        StaffOnly        => [qw(admin editor)],
        StaffOrDeveloper => [qw(admin developer editor)],
        map { $_ => [] } 'StafOnly', 'staffonly', 'Nobody', '',
    );
    my $guest = $APP->node_by_id( $Everything::CONF->guest_user );
    my %user = map { $_ => $people{$_} ? $APP->node_by_name( $people{$_}, 'user' ) : $guest } keys %people;
    for my $role ( ( sort keys %lets_in ), undef ) {
        my $page = Everything::PureGatePage->with_security($role)->new( content => { type => 'x' } );
        my @in = grep { $page->check_permission( Everything::Request->new( user => $user{$_} ), undef )->allowed } sort keys %user;
        is_deeply( \@in, $lets_in{ $role // '' }, 'security ' . ( defined $role ? "'$role'" : 'undef' ) . ' lets in: ' . ( join( ', ', @in ) || 'no one' ) );
    }
}

my @everyone = qw(guest member chanop developer editor admin);
my @staff    = qw(editor admin);
my @gates    = (
    [ 'What to do if E2 goes down', 'superdoc', \@everyone, { type => 'what_to_do_if_e2_goes_down' } ],
    [ 'Reset password', 'superdoc', \@everyone, { type => 'reset_password', resetPassword => { validForMinutes => 20 } } ],
    [ 'E2 Collaboration Nodes', 'superdoc', \@staff, { type => 'e2_collaboration_nodes' } ],
    [ 'Costume Remover', 'oppressor_superdoc', \@staff, { type => 'costume_remover' } ],
    [ 'Quick Rename', 'oppressor_superdoc', \@staff, { type => 'quick_rename', quickRename => { maxItems => 10 } } ],
    [ 'The Nodeshell Hopper', 'oppressor_superdoc', \@staff, { type => 'the_nodeshell_hopper', nodeshellHopper => {} } ],
);
for my $gate (@gates) {
    my ( $title, $type, $allowed, $payload ) = @$gate;
    my $id    = node_id( $title, $type );
    my %allow = map { $_ => 1 } @$allowed;
    for my $who (@everyone) {
        my $res   = get( "/node/$id", $who );
        my $page  = page_data($res)->{contentData};
        my $state = pagestate( "/api/pagestate?node_id=$id", $who );
        my $xml   = get( "/?node_id=$id&displaytype=xml", $who );
        my $xml_state = pagestate( "/api/pagestate?node_id=$id&displaytype=xml", $who );
        if ( $allow{$who} ) {
            is_deeply( $page, $payload, "$title: $who gets the page" );
            is_deeply( $state->{contentData}, $payload, '  and its pagestate' );
            is( $xml->code, 200, '  and its xml' );
            next;
        }
        # The node type may already turn them away (shown as Permission Denied), or the role does
        my $refused = $type eq 'superdoc'
            ? $res->code == 302 && $res->header('Location') eq "/node/$denied"
            : ( $page || {} )->{type} eq 'permission_denied';
        ok( $refused, "$title: $who gets Permission Denied" );
        isnt( ( $_->{contentData} || {} )->{type} // '', $payload->{type}, '  and no page data from pagestate' ) for $state, $xml_state;
        is( $xml->code, 403, '  nor its xml' );
    }
}

done_testing();
