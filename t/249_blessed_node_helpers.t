#!/usr/bin/perl
# getVars and canSeeDraft give the same answer for a blessed Everything::Node as for its node
# hashref (#4765).
#
# A blessed node keeps its row under NODEDATA, not in its own hash, so a helper that reads
# $node->{field} sees nothing: getVars returned {} for every blessed node, and canSeeDraft
# refused every draft to a blessed user (the Findings bug in #4641). getId and isGuest already
# resolve a blessed node; these two now do as well.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;

initEverything 'everything';

my $root  = $DB->getNode( 'root', 'user' );
my $stamp = time();
my %user  = map { $_ => $DB->getNode( $_, 'user' ) } qw(normaluser1 normaluser2 normaluser3 genericeditor);
$user{guest} = $DB->getNodeById( $Everything::CONF->guest_user );
plan skip_all => 'seed users missing' if grep { !$_ } values %user;

my $blessed = sub { $APP->node_by_id( $_[0]->{node_id} ) };

# --- getVars ------------------------------------------------------------------------------
for my $setting ( 'room topics', 'public rooms' ) {
    my $hash = $DB->getNode( $setting, 'setting' );
    my $obj  = $APP->node_by_name( $setting, 'setting' );
    SKIP: {
        skip "no '$setting' setting", 2 unless $hash && $obj;
        my $want = $APP->getVars($hash);
        ok( scalar( keys %$want ), "the '$setting' setting has vars to compare" );
        is_deeply( $APP->getVars($obj), $want, "getVars reads a blessed '$setting' like its hashref" );
    }
}

is_deeply( $APP->getVars( $blessed->( $user{normaluser1} ) ), $APP->getVars( $user{normaluser1} ),
    'getVars reads a blessed user like its hashref' );
is_deeply( $APP->getVars( $user{normaluser1}{node_id} ), $APP->getVars( $user{normaluser1} ),
    'and a node id still works' );
is( $APP->getVars(undef), undef, 'no node gives nothing' );

# --- canSeeDraft ---------------------------------------------------------------------------
my @created;
sub make_draft {
    my ( $status, $collaborators ) = @_;
    my $status_node = $DB->getNode( $status, 'publication_status' ) or return;
    my $id = $DB->insertNode( "blessed helpers draft $status $stamp", 'draft', $user{normaluser1},
        { doctext => "<p>$status</p>", publication_status => $status_node->{node_id},
          ( $collaborators ? ( collaborators => $collaborators ) : () ) } );
    push @created, $id if $id;
    return $id;
}

my %draft = (
    private  => make_draft('private'),
    shared   => make_draft( 'shared', 'normaluser3' ),
    findable => make_draft('findable'),
    review   => make_draft('review'),
);

for my $status ( sort keys %draft ) {
    my $id = $draft{$status};
    SKIP: {
        skip "could not create a $status draft", 1 unless $id;
        my $draft_hash = $DB->getNodeById($id);
        my $draft_obj  = $APP->node_by_id($id);
        for my $who ( sort keys %user ) {
            my $user_hash = $user{$who};
            my $user_obj  = $blessed->($user_hash);
            for my $disposition ( '', 'find', 'edit' ) {
                my $label = "$status draft, $who, disposition '$disposition'";
                my $want = $APP->canSeeDraft( $user_hash, $draft_hash, $disposition ) ? 1 : 0;
                is( $APP->canSeeDraft( $user_obj,  $draft_hash, $disposition ) ? 1 : 0, $want, "$label: blessed user" );
                is( $APP->canSeeDraft( $user_hash, $draft_obj,  $disposition ) ? 1 : 0, $want, "$label: blessed draft" );
                is( $APP->canSeeDraft( $user_obj,  $draft_obj,  $disposition ) ? 1 : 0, $want, "$label: both blessed" );
            }
        }
    }
}

# The comparison above only means something if the answers differ by user: spot-check a few.
SKIP: {
    skip 'drafts missing', 1 unless $draft{findable} && $draft{private};
    my $other = $blessed->( $user{normaluser2} );
    ok( $APP->canSeeDraft( $other, $APP->node_by_id( $draft{findable} ) ),  'a blessed member reads a findable draft' );
    ok( !$APP->canSeeDraft( $other, $APP->node_by_id( $draft{private} ) ),  'but not a private one' );
    ok( $APP->canSeeDraft( $blessed->( $user{normaluser1} ), $APP->node_by_id( $draft{private} ) ), 'its blessed author does' );
    ok( !$APP->canSeeDraft( $blessed->( $user{guest} ), $APP->node_by_id( $draft{findable} ) ), 'a blessed guest reads nothing' );
}

# Not a user (the -1 superuser sentinel, an unknown id): refused, not a crash.
SKIP: {
    skip 'no findable draft', 1 unless $draft{findable};
    my $answer = eval { $APP->canSeeDraft( -1, $draft{findable} ) };
    is( $@, '', 'canSeeDraft does not die for the -1 sentinel' );
    ok( !$answer, 'and refuses it' );
    ok( !eval { $APP->canSeeDraft( 999999999, $draft{findable} ) }, 'an unknown user id is refused' );
}

$DB->nukeNode( $DB->getNodeById($_), $root ) for grep { $DB->getNodeById($_) } reverse @created;

done_testing();
