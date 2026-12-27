#!/usr/bin/perl -w
#
# What the site does besides storing or removing a node when one is made, copied or deleted:
# who owns it, the discussion it starts, the table it needs, the entry in the security log.
# All of it through the real routes.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use Everything::SecurityLog qw(:events);
use TestRoute;
use TestSeed;

initEverything 'everything';
my $DB    = $Everything::DB;
my $APP   = $Everything::APP;
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my $admin  = $DB->getNode( 'e2e_admin', 'user' );
my $author = TestSeed::make_user( $DB, $APP, label => 'nodes', password => 'new nodes' );
my $gods   = $DB->getNode( 'gods', 'usergroup' )->{node_id};
my $CE     = $DB->getNode( 'Content Editors', 'usergroup' )->{node_id};

my @made;
END {
    if ($DB) {
        for my $id ( reverse @made ) {
            my $n = $id && $DB->getNodeById( $id, 'force' ) or next;
            $DB->nukeNode( $n, -1, 1, 1 );
            $DB->sqlDelete( 'nodenote', "nodenote_nodeid=$id" );
        }
        TestSeed::cleanup($DB);
    }
}

sub fresh { my ($id) = @_; return $id && $DB->getNodeById( $id, 'force' ); }
sub made  { my ($r) = @_; push @made, $r->{node_id} || $r->{cloned_node_id}; return $made[-1]; }
sub create {
    my ( $user, $type, $title ) = @_;
    return $route->post( $user, '/api/node/create', { type => $type, title => $title } );
}
sub copy {
    my ( $id, $title ) = @_;
    return fresh( made( $route->post( $admin, "/api/nodes/$id/action/clone", { title => $title } ) ) );
}
sub notes { my ($id) = @_; return $DB->{dbh}->selectcol_arrayref( 'SELECT notetext FROM nodenote WHERE nodenote_nodeid=?', {}, $id ); }

subtest 'a room belongs to the admins' => sub {
    my $room = fresh( made( create( $admin, 'room', "Room made $$" ) ) );
    is( $room->{author_user}, $gods, 'made' );
    is( copy( $room->{node_id}, "Room copied $$" )->{author_user}, $gods, 'copied' );
};

subtest 'a podcast belongs to the podcasters, and remembers who made it' => sub {
    my $podpeople = $DB->getNode( 'podpeople', 'usergroup' ) or plan skip_all => 'no podpeople group here';
    my $podcast = fresh( made( create( $admin, 'podcast', "Podcast made $$" ) ) );
    is( $podcast->{author_user},    $podpeople->{node_id}, 'owner' );
    is( $podcast->{createdby_user}, $admin->{node_id},     'maker' );
    is( copy( $podcast->{node_id}, "Podcast copied $$" )->{author_user}, $podpeople->{node_id}, 'a copy has the same owner' );
};

subtest 'a node forward belongs to the editors, with a note of who made it' => sub {
    my $forward = fresh( made( create( $admin, 'node_forward', "Forward made $$" ) ) );
    is( $forward->{author_user}, $CE, 'owner' );
    is_deeply( notes( $forward->{node_id} ), ['Created by [e2e_admin[user]]'], 'note' );

    my $target = fresh( made( create( $admin, 'e2node', "Forward target $$" ) ) );
    my $r = $route->post( $admin, "/api/admin/node/$forward->{node_id}/basicedit", { fields => { doctext => "Forward target $$" } } );
    ok( $r->{success}, 'edited' ) or diag explain $r;
    is( fresh( $forward->{node_id} )->{doctext}, $target->{node_id}, 'a target given by title is stored as its id' );
};

subtest 'a database table node makes its table' => sub {
    my $name = "zz_made_$$";
    my $type = $DB->getType('dbtable');
    my $id   = made( create( $admin, 'dbtable', $name ) );
    ok( $id, 'node made' );
    ok( $DB->tableExists($name), 'table made' );
    copy( $id, "zz_copied_$$" );
    ok( $DB->tableExists("zz_copied_$$"), 'and one for a copy' );
    $DB->{dbh}->do("DROP TABLE IF EXISTS $_") for $name, "zz_copied_$$";
};

subtest 'a category belongs to whoever makes it' => sub {
    is( fresh( made( create( $admin, 'category', "Category made $$" ) ) )->{author_user}, $admin->{node_id}, 'made' );
};

subtest 'a new discussion is its own first comment' => sub {
    my $made = fresh( made( create( $admin, 'debate', "Discussion made $$" ) ) );
    is( $made->{root_debatecomment}, $made->{node_id}, 'made without a usergroup' );
    is( $made->{author_user}, $admin->{node_id}, 'its author' );

    my $r = $route->post( $admin, '/api/debatecomments/action/create', { title => "Discussion opened $$", doctext => 'hello', restricted => $gods } );
    my $opened = fresh( made($r) );
    is( $opened->{root_debatecomment}, $opened->{node_id}, 'opened for a usergroup' );
    is( $opened->{doctext}, 'hello', 'with its text' );

    my $copy = copy( $opened->{node_id}, "Discussion copied $$" );
    is( $copy->{root_debatecomment}, $copy->{node_id}, 'copied' );
};

for my $how (qw(debatecomments nodes)) {
    subtest "deleting a discussion deletes its replies ($how)" => sub {
        my $top = made( $route->post( $admin, '/api/debatecomments/action/create', { title => "Discussion $how $$", restricted => $gods } ) );
        my $one = made( $route->post( $admin, "/api/debatecomments/$top/action/reply", { title => 're: one', doctext => 'one' } ) );
        my $two = made( $route->post( $admin, "/api/debatecomments/$one/action/reply", { title => 're: two', doctext => 'two' } ) );
        ok( fresh($two), 'a reply to a reply' );
        is( fresh($two)->{root_debatecomment}, $top, 'in the discussion' );

        my $r = $route->post( $admin, "/api/$how/$top/action/delete" );
        is( $r->{deleted_count}, 3, 'counted' ) if $how eq 'debatecomments';
        ok( !fresh($_), 'gone' ) for $top, $one, $two;
        is( $DB->sqlSelect( 'COUNT(*)', 'tomb', "node_id IN ($top,$one,$two)" ), 3, 'and kept in the tomb' );
    };
}

subtest 'a writeup is published from a draft, not made here' => sub {
    my $title = "Stray writeup $$";
    for my $who ( $author, $admin ) {
        my $r = create( $who, 'writeup', $title );
        push @made, $r->{node_id} if $r->{node_id};
        ok( !$r->{success}, "refused for $who->{title}" );
        ok( $r->{error}, 'with a reason' );
    }
    ok( !$DB->getNode( $title, 'writeup' ), 'nothing was made' );
};

subtest 'an admin deleting a writeup removes it from the site first' => sub {
    my $title = "Deleted writeup $$ " . time;
    my $thing = $DB->getNode( 'thing', 'writeuptype' )->{node_id};
    my $draft = $route->post( $author, '/api/drafts', { title => $title, doctext => 'Some words about it' } )->{draft}{node_id};
    my $e2node = made( create( $author, 'e2node', $title ) );
    my $r     = $route->post( $author, "/api/drafts/$draft/publish", { wrtype_writeuptype => $thing, parent_e2node => $e2node } );
    ok( $r->{success}, 'published' ) or return diag explain $r;
    push @made, my $wu = $draft;

    $route->post( $admin, "/api/nodes/$wu/action/delete" );
    ok( !fresh($wu), 'deleted' );
    is( $DB->sqlSelect( 'COUNT(*)', $_->[0], "$_->[1]=$wu" ), 0, "nothing left in $_->[0]" )
        for [qw(writeup writeup_id)], [qw(draft draft_id)], [qw(newwriteup node_id)], [qw(publish publish_id)], [qw(nodegroup node_id)];
    is( $DB->sqlSelect( 'COUNT(*)', 'seclog', 'seclog_event=' . SECLOG_MASSACRE . ' AND seclog_details LIKE ' . $DB->quote("[$title]%") ), 1, 'logged' );
    is( $DB->sqlSelect( 'COUNT(*)', 'tomb', "node_id=$wu" ), 1, 'kept in the tomb' );
};

subtest 'deleting a member is logged and takes them out of the chat room' => sub {
    my %by = (
        'the delete button' => sub { $route->post( $admin, "/api/nodes/$_[0]{node_id}/action/delete" ) },
        'the cleanup page'  => sub { $route->post( $admin, '/api/admin/users/cleanup', { usernames => [ $_[0]{title} ] } ) },
    );
    for my $how ( sort keys %by ) {
        my $gone = TestSeed::make_user( $DB, $APP, label => 'gone' );
        my $id   = $gone->{node_id};
        $DB->sqlInsert( 'room', { member_user => $id } );
        my $r = $by{$how}->($gone);
        ok( !fresh($id), "$how: deleted" ) or diag explain $r;
        is_deeply(
            $DB->{dbh}->selectall_arrayref( 'SELECT seclog_user, seclog_details FROM seclog WHERE seclog_event=? AND seclog_details LIKE ?',
                {}, SECLOG_USER_DELETION, "%(node_id $id)" ),
            [ [ $admin->{node_id}, "Deleted user $gone->{title} (node_id $id)" ] ],
            "$how: logged once, with who did it"
        );
        is( $DB->sqlSelect( 'COUNT(*)', 'room', "member_user=$id" ), 0, "$how: not in the room" );
    }
};

subtest 'a member who may not delete a member leaves no trace' => sub {
    my $kept = TestSeed::make_user( $DB, $APP, label => 'kept' );
    $route->post( $author, "/api/nodes/$kept->{node_id}/action/delete" );
    ok( fresh( $kept->{node_id} ), 'still there' );
    is( $DB->sqlSelect( 'COUNT(*)', 'seclog', 'seclog_event=' . SECLOG_USER_DELETION . " AND seclog_details LIKE '%(node_id $kept->{node_id})'" ), 0, 'nothing logged' );
};

done_testing();
