#!/usr/bin/perl
# The Neglected Drafts nodelet lists drafts up for review, an editor queue: its data reaches
# editors who have the nodelet, through the real page-state route. Users here are planted.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use Everything::Constants;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $stash = $DB->stashData('neglecteddrafts');
my @titles = map { $_->{title} } grep { ref $_ eq 'HASH' && $_->{title} }
    map { @{ ref $stash eq 'HASH' && ref $stash->{$_} eq 'ARRAY' ? $stash->{$_} : [] } } qw(editor author);
plan skip_all => 'no neglected drafts in this database' unless @titles;

my $editors = $DB->getNode( 'Content Editors', 'usergroup' );
plan skip_all => 'no Content Editors group' unless $editors;

my $member = TestSeed::make_user( $DB, $APP, label => 'nd-member', password => 'blah' );
my $editor = TestSeed::make_user( $DB, $APP, label => 'nd-editor', password => 'blah' );
ok( $member && $editor, 'a member and an editor' );
$DB->insertIntoNodegroup( $editors, -1, $editor );
END {
    if ($DB) {
        $DB->removeFromNodegroup( $DB->getNode( 'Content Editors', 'usergroup' ), $editor, -1 ) if $editor;
        TestSeed::cleanup($DB);
    }
}
ok( $APP->get_blessed_node($DB->getNodeById( $editor->{node_id}, 'force' ))->is_editor, 'the editor is in Content Editors' );

my $nodelets = join ',', 262, Everything::Constants::NODELET_NEGLECTEDDRAFTS;
Everything::Settings->save( $_, { nodelets => $nodelets } ) for $member, $editor;

sub page_state {
    my ($user) = @_;
    my $row = $DB->getNodeById( $user->{node_id}, 'force' );
    my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$row->{title}|$row->{passwd}");
    my $res = $test->request( HTTP::Request::Common::GET( '/api/pagestate', Cookie => $cookie ) );
    return ( eval { decode_json( $res->content ) } || {}, $res->decoded_content // '' );
}

my ( $as_editor, $editor_body ) = page_state($editor);
ok( ref $as_editor->{neglectedDrafts} eq 'HASH', 'an editor with the nodelet gets its drafts' );
ok( index( $editor_body, $titles[0] ) >= 0, '  including a draft up for review' );

my ( $as_member, $member_body ) = page_state($member);
ok( !defined $as_member->{neglectedDrafts}, 'a member with the nodelet gets no drafts list' );
ok( !( grep { index( $member_body, $_ ) >= 0 } @titles ), '  and no draft titles anywhere on the page' );

done_testing();
