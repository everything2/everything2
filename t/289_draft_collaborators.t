#!/usr/bin/perl
# Authors set who collaborates on a draft (#4773).
#
# The draft's collaborators column decides who may edit it (can_edit), but nothing
# since the old status form could set it. PUT /api/drafts/:id now takes collaborators from the
# author: names between commas, stored as the site spells them, checked before anything saves.
#
# Saves go through POST, the documented alias of PUT (Plack::Test does not hand PUT bodies on).
# Drafts are created here through the API and nuked at the end.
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

my %user = map { $_ => $DB->getNode( $_, 'user' ) } qw(normaluser7 normaluser8 normaluser9 normaluser1);
for ( sort keys %user ) { plan skip_all => "missing test user $_" unless $user{$_} }
my $group = $DB->getNode( 'ironnoders2026', 'usergroup' );
plan skip_all => 'missing usergroup ironnoders2026' unless $group;

my ( $author, $collab, $outsider, $member ) = @user{qw(normaluser7 normaluser8 normaluser9 normaluser1)};

sub cookie_for {
    my ($u) = @_;
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
}

sub api {
    my ( $u, $method, $path, $body ) = @_;
    my @headers = $u ? ( Cookie => cookie_for($u) ) : ();
    my $req;
    if ( $method eq 'GET' ) {
        $req = HTTP::Request::Common::GET( $path, @headers );
    } else {
        my $content = encode_json( $body || {} );
        $req = HTTP::Request->new( $method, $path,
            [ @headers, 'Content-Type' => 'application/json', 'Content-Length' => length $content ], $content );
    }
    my $res = $test->request($req);
    return eval { decode_json( $res->content ) } || { http => $res->code };
}

my @drafts;

sub fresh { return $DB->getNodeById( $_[0], 'force' ) }

sub new_draft {
    my ($status) = @_;
    my $made = api( $author, 'POST', '/api/drafts',
        { title => "collaborators draft " . time . int( rand 1e6 ), doctext => '<p>original</p>' } );
    my $id = $made->{draft}{node_id} or BAIL_OUT( 'could not create a draft: ' . encode_json($made) );
    push @drafts, $id;
    my $set = api( $author, 'POST', "/api/drafts/$id", { status => $status } );
    BAIL_OUT( "could not set status $status: " . encode_json($set) ) unless $set->{success};
    return $id;
}

subtest 'the author names collaborators, who can then edit' => sub {
    my $id = new_draft('shared');
    ok( !$APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($collab) ), 'before: normaluser8 may not edit it' );

    my $res = api( $author, 'POST', "/api/drafts/$id", { collaborators => ' NormalUser8 ,ironnoders2026, normaluser8,' } );
    ok( $res->{success}, 'the author saves a list' ) or diag explain $res;
    is( $res->{updated}{collaborators}, 'normaluser8, ironnoders2026',
        'names are stored as the site spells them, without repeats or blanks' );
    is( fresh($id)->{collaborators}, 'normaluser8, ironnoders2026', 'and that is what the draft holds' );

    ok( $APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($collab) ), 'normaluser8 may now edit it' );
    ok( $APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($member) ), 'so may a member of the usergroup' );
    ok( !$APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($outsider) ), 'but not someone left off' );

    ok( api( $collab, 'POST', "/api/drafts/$id", { doctext => '<p>by the collaborator</p>' } )->{success},
        'and the collaborator saves through the API' );
    is( fresh($id)->{doctext}, '<p>by the collaborator</p>', 'their text is the draft' );
};

subtest 'everybody, and clearing the list' => sub {
    my $id = new_draft('shared');
    ok( api( $author, 'POST', "/api/drafts/$id", { collaborators => 'Everybody' } )->{success}, 'everybody is accepted' );
    is( fresh($id)->{collaborators}, 'everybody', 'and stored' );
    ok( $APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($outsider) ), 'so anyone logged in may edit it' );

    ok( api( $author, 'POST', "/api/drafts/$id", { collaborators => '' } )->{success}, 'an empty list is accepted' );
    is( fresh($id)->{collaborators}, '', 'which clears it' );
    ok( !$APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($outsider) ), 'and nobody else may edit it' );
};

subtest 'a bad list saves nothing' => sub {
    my $id = new_draft('shared');
    api( $author, 'POST', "/api/drafts/$id", { collaborators => 'normaluser8' } );

    my $res = api( $author, 'POST', "/api/drafts/$id",
        { collaborators => 'normaluser9, nobody by this name 4773', doctext => '<p>changed</p>', title => 'changed' } );
    ok( !$res->{success}, 'an unknown name is refused' );
    is( $res->{error}, 'invalid_collaborators', 'invalid_collaborators' );
    like( $res->{message}, qr/nobody by this name 4773/, 'the message names it' );
    my $draft = fresh($id);
    is( $draft->{collaborators}, 'normaluser8', 'the list is unchanged' );
    is( $draft->{doctext}, '<p>original</p>', 'and so is the text sent with it' );
    isnt( $draft->{title}, 'changed', 'and the title' );

    $res = api( $author, 'POST', "/api/drafts/$id", { collaborators => 'Guest User' } );
    ok( !$res->{success}, 'Guest User is refused' );
    like( $res->{message}, qr/Guest User/, 'with its own message' );

    $res = api( $author, 'POST', "/api/drafts/$id", { collaborators => join( ',', ('normaluser8') x 3, ('everybody') x 2 ) . ',' . ( 'x' x 300 ) } );
    ok( !$res->{success}, 'a name that cannot exist is refused' );

    $res = api( $author, 'POST', "/api/drafts/$id", { collaborators => [ 'normaluser8' ] } );
    ok( !$res->{success}, 'a list sent as an array is refused' );
    is( fresh($id)->{collaborators}, 'normaluser8', 'and the list is still unchanged' );
};

subtest 'a list too long for the column is refused' => sub {
    my $id    = new_draft('shared');
    my @names = map { "normaluser$_" } 1 .. 30;
    my $res   = api( $author, 'POST', "/api/drafts/$id", { collaborators => join( ',', @names ) } );
    ok( !$res->{success}, '30 names do not fit' );
    like( $res->{message}, qr/255/, 'and the message says why' );
    is( fresh($id)->{collaborators} // '', '', 'nothing was stored' );
};

subtest 'only the author sets collaborators' => sub {
    my $id = new_draft('shared');
    api( $author, 'POST', "/api/drafts/$id", { collaborators => 'normaluser8' } );

    my $res = api( $collab, 'POST', "/api/drafts/$id", { collaborators => 'normaluser8, normaluser9', doctext => '<p>x</p>' } );
    ok( !$res->{success}, 'a collaborator cannot change the list' );
    is( $res->{error}, 'permission_denied', 'permission_denied' );
    is( fresh($id)->{collaborators}, 'normaluser8', 'the list is unchanged' );
    is( fresh($id)->{doctext}, '<p>original</p>', 'and nothing else in that request was saved' );

    ok( !api( $outsider, 'POST', "/api/drafts/$id", { collaborators => 'normaluser9' } )->{success},
        'nor can someone not named' );
    ok( !api( undef, 'POST', "/api/drafts/$id", { collaborators => 'everybody' } )->{success}, 'nor a guest' );
    is( fresh($id)->{collaborators}, 'normaluser8', 'still unchanged' );
};

subtest 'the list is shown to the author only' => sub {
    my $id = new_draft('shared');
    api( $author, 'POST', "/api/drafts/$id", { collaborators => 'normaluser8' } );

    my $mine = api( $author, 'GET', "/api/drafts/$id" );
    is( $mine->{draft}{collaborators}, 'normaluser8', 'the author gets it from GET /api/drafts/:id' );
    my $theirs = api( $collab, 'GET', "/api/drafts/$id" );
    ok( $theirs->{success}, 'the collaborator can read the draft' );
    ok( !exists $theirs->{draft}{collaborators}, 'but is not given the list' );

    my $list = api( $author, 'GET', '/api/drafts?limit=100' );
    my ($row) = grep { $_->{node_id} == $id } @{ $list->{drafts} || [] };
    is( $row && $row->{collaborators}, 'normaluser8', "and from the author's draft list" );
};

END {
    for my $id (@drafts) {
        $DB->{dbh}->do( 'DELETE FROM autosave WHERE node_id = ?', {}, $id );
        my $draft = $DB->getNodeById( $id, 'force' );
        $DB->nukeNode( $draft, -1, 1 ) if $draft;
    }
}

done_testing();
