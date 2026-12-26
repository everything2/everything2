#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 460_podcast_recording_and_client_pages.t
#
# The pages of podcasts, recordings and API clients: who reads them, who gets the
# edit form, and what each is given to show.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use PageTest;

my $t = PageTest->new('media') or plan skip_all => 'app.psgi unavailable';
my $DB = $t->DB;
my $GONE = 2_000_000_001;    # no such node

my $owner  = $t->someone(owner => $t->member());
my $reader = $t->member();
my $writer = $t->member();
my $e2node = $t->node('a story', 'e2node');
my $story  = $t->writeup($e2node, $writer);

my $podcast = $t->node('podcast', 'podcast', $owner, { description => 'Stories, [read aloud]', link => 'https://example.com/show.mp3',
    pubdate => '2009-02-03 04:05:06', createdby_user => $writer });
my $recording = $t->node('recording', 'recording', $owner, { link => 'https://example.com/story.mp3', recording_of => $story,
    read_by => $reader, appears_in => $podcast });
my $EVERYONE = 'guest member owner editor admin';

subtest 'a recording' => sub {
    is($t->who_gets($recording, 'display', 'recording'), $EVERYONE, 'everyone can read about it');
    is($t->who_gets($recording, 'edit', 'recording_edit'), 'owner admin', 'its owner and admins get the form');
    is($t->who_gets($recording, 'basicedit', 'basicedit'), 'admin', 'only admins get the raw fields');

    my %shown = (
        'recording.node_id'                   => $recording,
        'recording.title'                     => $t->title($recording),
        'recording.link'                      => 'https://example.com/story.mp3',
        'recording.recording_of.node_id'      => $story,
        'recording.recording_of.title'        => $t->title($story),
        'recording.recording_of.author.title' => $t->title($writer),
        'recording.read_by.node_id'           => $reader,
        'recording.read_by.title'             => $t->title($reader),
        'recording.appears_in.node_id'        => $podcast,
        'recording.appears_in.title'          => $t->title($podcast),
    );
    $t->sends($_->[0], $recording, 'display', { %shown, can_edit => $_->[1] }, "$_->[0]: what it is of, who reads it, where it appears" . ($_->[1] ? ', and an edit link' : ''))
        for [ guest => 0 ], [ member => 0 ], [ owner => 1 ], [ editor => 0 ], [ admin => 1 ];
    $t->sends(owner => $recording, 'edit', \%shown, 'the form starts with the same');
};

subtest 'a podcast' => sub {
    is($t->who_gets($podcast, 'display', 'podcast'), $EVERYONE, 'everyone can read about it');
    is($t->who_gets($podcast, 'edit', 'podcast_edit'), 'owner admin', 'its owner and admins get the form');
    is($t->who_gets($podcast, 'basicedit', 'basicedit'), 'admin', 'only admins get the raw fields');

    my %shown = (
        'podcast.node_id'                => $podcast,
        'podcast.title'                  => $t->title($podcast),
        'podcast.description'            => 'Stories, [read aloud]',
        'podcast.link'                   => 'https://example.com/show.mp3',
        'recordings.#'                   => 1,
        'recordings.0.node_id'           => $recording,
        'recordings.0.title'             => $t->title($recording),
        'recordings.0.link'              => 'https://example.com/story.mp3',
        'recordings.0.recording_of.title'=> $t->title($story),
        'recordings.0.read_by.title'     => $t->title($reader),
    );
    # A podcast belongs to a group; the page credits whoever made it
    $t->sends($_->[0], $podcast, 'display', { %shown, 'podcast.author.title' => $t->title($writer), can_edit => $_->[1] }, "$_->[0]: the podcast, its maker and its recordings")
        for [ guest => 0 ], [ owner => 1 ];
    $t->sends(owner => $podcast, 'edit', { %shown, 'podcast.pubdate' => '2009-02-03 04:05:06' }, 'the form starts with the same, and its date');
};

subtest 'a podcast that belongs to a group' => sub {
    my $group = $t->node('podcasters', 'usergroup', $t->root);
    $DB->insertIntoNodegroup($t->fresh($group), -1, [ $t->id_of('member') ]);
    my $shared = $t->node('shared podcast', 'podcast', $group);
    is($t->who_gets($shared, 'edit', 'podcast_edit'), 'member admin', 'can be edited by any member of it');
};

subtest 'podcasts and recordings with parts missing' => sub {
    my $bare = $t->node('bare recording', 'recording', $owner);
    my %nothing = ('recording.link' => '', map { ("recording.$_" => undef) } qw(recording_of read_by appears_in));
    $t->sends(guest => $bare, 'display', \%nothing, 'nothing filled in yet');

    my $orphan = $t->node('orphan recording', 'recording', $owner, { map { $_ => $GONE } qw(recording_of read_by appears_in) });
    $t->sends(guest => $orphan, 'display', \%nothing, 'everything it points to is gone');
    is($t->who_gets($orphan, 'edit', 'recording_edit'), 'owner admin', 'and it can still be put right');

    my $empty = $t->node('empty podcast', 'podcast', $owner, { createdby_user => $GONE });
    $t->sends(guest => $empty, 'display', { 'recordings.#' => 0, 'podcast.description' => '', 'podcast.author.title' => 'Unknown' }, 'a podcast with no recordings, by nobody we know');

    $t->node('stray', 'recording', $owner, { appears_in => $empty, recording_of => $GONE, read_by => $GONE });
    $t->sends($_->[0], $empty, $_->[1], { 'recordings.#' => 1, 'recordings.0.title' => $t->stamp . ' stray', 'recordings.0.read_by' => undef, 'recordings.0.recording_of' => undef },
        "$_->[1]: a recording of something gone is still listed") for [ guest => 'display' ], [ owner => 'edit' ];
};

subtest 'an API client' => sub {
    my $clientdev = $DB->getNode('clientdev', 'usergroup')->{node_id};
    $t->someone(developer => $DB->getNode('genericdev', 'user')->{node_id});
    my %fields = (version => '1.2', homeurl => 'https://example.com/', dlurl => 'https://example.com/get', clientstr => 'Reader/1.2', doctext => 'Reads [everything]');
    my $client = $t->node('client', 'e2client', $clientdev, \%fields);

    is($t->who_gets($client, 'display', 'e2client'), 'developer admin', 'client developers and admins read about it');
    is($t->who_gets($client, 'display', 'permission_denied'), 'guest member owner editor', 'nobody else does');
    is($t->who_gets($client, 'edit', 'e2client_edit'), 'developer admin', 'and the same people edit it');

    my %shown = ('e2client.node_id' => $client, 'e2client.title' => $t->title($client), map { ("e2client.$_" => $fields{$_}) } keys %fields);
    $t->sends(developer => $client, 'display', { %shown, 'e2client.author.title' => 'clientdev', can_edit => 1 }, 'what the page shows');
    $t->sends(developer => $client, 'edit', \%shown, 'what the form starts with');

    my $theirs = $t->node('their client', 'e2client', $t->root);
    $t->sends(developer => $theirs, 'display', { can_edit => 0, 'e2client.doctext' => '', 'e2client.homeurl' => '' }, "someone else's empty client has no edit link");
    is($t->who_gets($theirs, 'edit', 'e2client_edit'), 'admin', 'nor its form');

    my $orphan = $t->node('orphan client', 'e2client', $GONE);
    $t->sends(developer => $orphan, 'display', { 'e2client.author.title' => 'Unknown' }, 'a client whose maker is gone');
};

$t->nobody_visited;
done_testing();
