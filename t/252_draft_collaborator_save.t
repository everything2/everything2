#!/usr/bin/perl
# A draft's collaborators can save it (#4760).
#
# The draft page offered collaborators an Edit button, but every save was author-only. As on the
# original draft page, a collaborator the draft lets edit it (can_edit) saves the text
# and title; status, publishing and deleting stay with the author. The previous text goes into
# the author's version history, whoever saves. Every member of a usergroup named as a
# collaborator counts, not just some of them.
#
# Drafts are created here through the API and nuked at the end, with their history rows.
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

my %user = map { $_ => $DB->getNode( $_, 'user' ) }
  qw(normaluser7 normaluser8 normaluser9 genericeditor), map { "normaluser$_" } 1 .. 6;
for ( sort keys %user ) { plan skip_all => "missing test user $_" unless $user{$_} }
my $group = $DB->getNode( 'ironnoders2026', 'usergroup' );
plan skip_all => 'missing usergroup ironnoders2026' unless $group;

my ( $author, $collab, $outsider ) = @user{qw(normaluser7 normaluser8 normaluser9)};

sub cookie_for {
    my ($u) = @_;
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}");
}

sub api {
    my ( $u, $method, $path, $body ) = @_;
    my @headers = $u ? ( Cookie => cookie_for($u) ) : ();
    my $req =
        $method eq 'DELETE'
      ? HTTP::Request::Common::DELETE( $path, @headers )
      : HTTP::Request::Common::POST(
        $path, @headers,
        'Content-Type' => 'application/json',
        Content        => encode_json( $body || {} )
      );
    my $res = $test->request($req);
    return eval { decode_json( $res->content ) } || { http => $res->code };
}

my @drafts;

sub fresh { return $DB->getNodeById( $_[0], 'force' ) }

# A draft by normaluser7 with the given status, collaborators and text
sub new_draft {
    my ( $status, $collaborators, $text ) = @_;
    my $made = api( $author, 'POST', '/api/drafts',
        { title => "collab draft $status " . time . int( rand 1e6 ), doctext => $text } );
    my $id = $made->{draft}{node_id} or BAIL_OUT( 'could not create a draft: ' . encode_json($made) );
    push @drafts, $id;
    my $staff_only = $status eq 'removed';    # the site gives a draft this one, not its author
    my $set = api( $author, 'POST', "/api/drafts/$id",
        { collaborators => $collaborators, $staff_only ? () : ( status => $status ) } );
    BAIL_OUT( "could not set status $status: " . encode_json($set) ) unless $set->{success};
    if ($staff_only) {
        my $draft = $DB->getNodeById( $id, 'force' );
        $draft->{publication_status} = $DB->getNode( $status, 'publication_status' )->{node_id};
        $DB->updateNode( $draft, -1 ) or BAIL_OUT("could not set status $status");
    }
    return $id;
}

sub history_owners {
    my ($id) = @_;
    return $DB->{dbh}->selectcol_arrayref(
        'SELECT DISTINCT author_user FROM autosave WHERE node_id = ? ORDER BY author_user', {}, $id );
}

subtest 'a named collaborator saves the text and title of a shared draft' => sub {
    my $id = new_draft( 'shared', 'normaluser8', '<p>the author wrote this</p>' );

    my $res = api( $collab, 'POST', "/api/drafts/$id", { doctext => '<p>a collaborator added this</p>' } );
    ok( $res->{success}, 'the save succeeds' ) or diag explain $res;
    is( fresh($id)->{doctext}, '<p>a collaborator added this</p>', 'and the draft has the new text' );
    is_deeply( history_owners($id), [ $author->{node_id} ],
        "the replaced text is in the author's version history" );

    $res = api( $collab, 'POST', "/api/drafts/$id", { title => 'retitled by a collaborator' } );
    ok( $res->{success}, 'a title change succeeds' );
    is( fresh($id)->{title}, 'retitled by a collaborator', 'and the draft is retitled' );
};

subtest 'status, publishing and deleting stay with the author' => sub {
    my $id = new_draft( 'shared', 'normaluser8', '<p>original</p>' );

    my $res = api( $collab, 'POST', "/api/drafts/$id", { status => 'public', doctext => '<p>changed</p>' } );
    ok( !$res->{success}, 'a collaborator cannot change the status' );
    is( $res->{error}, 'permission_denied', 'permission_denied' );
    my $draft = fresh($id);
    is( $DB->getNodeById( $draft->{publication_status} )->{title}, 'shared', 'the status is unchanged' );
    is( $draft->{doctext}, '<p>original</p>', 'and nothing else in that request was saved' );

    my $e2node = $DB->getNode( 'tomato', 'e2node' );
    my $thing  = $DB->getNode( 'thing',  'writeuptype' );
    $res = api( $collab, 'POST', "/api/drafts/$id/publish",
        { parent_e2node => $e2node && $e2node->{node_id}, wrtype_writeuptype => $thing && $thing->{node_id} } );
    ok( !$res->{success}, 'a collaborator cannot publish it' );
    is( fresh($id)->{type}{title}, 'draft', 'it is still a draft' );

    $res = api( $collab, 'DELETE', "/api/drafts/$id" );
    ok( !$res->{success}, 'a collaborator cannot delete it' );
    ok( fresh($id), 'it still exists' );
};

subtest 'only collaborators the draft lets edit it can save' => sub {
    my $shared = new_draft( 'shared', 'normaluser8', '<p>original</p>' );
    for my $who ( [ $outsider, 'someone not named' ], [ undef, 'a guest' ] ) {
        my $res = api( $who->[0], 'POST', "/api/drafts/$shared", { doctext => '<p>not theirs</p>' } );
        ok( !$res->{success}, "$who->[1] cannot save it" );
    }
    is( fresh($shared)->{doctext}, '<p>original</p>', 'the draft is unchanged' );

    # private: collaborators may read it, not edit it (as the original status form said)
    my $private = new_draft( 'private', 'normaluser8', '<p>original</p>' );
    my $res     = api( $collab, 'POST', "/api/drafts/$private", { doctext => '<p>changed</p>' } );
    ok( !$res->{success}, 'a collaborator cannot save a private draft' );
    is( fresh($private)->{doctext}, '<p>original</p>', 'which is unchanged' );

    for my $status (qw(public findable)) {
        my $id = new_draft( $status, 'normaluser8', '<p>original</p>' );
        ok( api( $collab, 'POST', "/api/drafts/$id", { doctext => "<p>$status edit</p>" } )->{success},
            "a collaborator can save a $status draft" );
        ok( !api( $outsider, 'POST', "/api/drafts/$id", { doctext => '<p>x</p>' } )->{success},
            "someone not named cannot, though they can read it" );
    }

    my $everybody = new_draft( 'shared', 'everybody', '<p>original</p>' );
    ok( api( $outsider, 'POST', "/api/drafts/$everybody", { doctext => '<p>anyone</p>' } )->{success},
        'anyone logged in can save a draft shared with everybody' );
    ok( !api( undef, 'POST', "/api/drafts/$everybody", { doctext => '<p>guest</p>' } )->{success},
        'but not a guest' );
};

subtest 'every member of a usergroup named as a collaborator can save' => sub {
    my $id = new_draft( 'shared', 'normaluser8, ironnoders2026', '<p>original</p>' );
    for my $n ( 1 .. 6 ) {
        my $member = $user{"normaluser$n"};
        ok( $APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($member) ), "normaluser$n may edit it" );
        ok( api( $member, 'POST', "/api/drafts/$id", { doctext => "<p>by member $n</p>" } )->{success},
            "normaluser$n saves it" );
    }
    is( fresh($id)->{doctext}, '<p>by member 6</p>', 'the last save is the text' );
    ok( !$APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($outsider) ), 'a non-member may not' );
};

subtest 'editors read removed drafts but edit only those they are named on' => sub {
    my $id     = new_draft( 'removed', 'normaluser8', '<p>original</p>' );
    my $editor = $user{genericeditor};
    ok( $APP->get_blessed_node( fresh($id) )->can_read_node( $APP->get_blessed_node($editor) ), 'an editor can read a removed draft' );
    ok( !$APP->get_blessed_node( fresh($id) )->can_edit( $APP->get_blessed_node($editor) ), 'but not edit one they are not named on' );
    ok( !api( $editor, 'POST', "/api/drafts/$id", { doctext => '<p>editor</p>' } )->{success},
        'so their save is refused' );
};

subtest "the author's saves are unchanged" => sub {
    my $id  = new_draft( 'shared', 'normaluser8', '<p>first</p>' );
    my $res = api( $author, 'POST', "/api/drafts/$id", { doctext => '<p>second</p>', status => 'public' } );
    ok( $res->{success}, 'the author saves text and status' );
    my $draft = fresh($id);
    is( $draft->{doctext}, '<p>second</p>', 'text saved' );
    is( $DB->getNodeById( $draft->{publication_status} )->{title}, 'public', 'status saved' );
    is_deeply( history_owners($id), [ $author->{node_id} ], 'history filed under the author' );
};

END {
    for my $id (@drafts) {
        $DB->{dbh}->do( 'DELETE FROM autosave WHERE node_id = ?', {}, $id );
        my $draft = $DB->getNodeById( $id, 'force' );
        $DB->nukeNode( $draft, -1, 1 ) if $draft;
    }
}

done_testing();
