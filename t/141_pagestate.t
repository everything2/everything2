#!/usr/bin/perl -w
#
# Everything::PageState: what React is given to draw a page from. Members here are real ones with other
# settings, which aren't saved.
#
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use Everything::Constants;
use Everything::PageState;
use Everything::Request;
use TestSeed;
use WriteTest;

my $t = WriteTest->new('pagestate') or plan skip_all => 'app.psgi unavailable';
my ($APP, $DB) = ($t->APP, $t->DB);
my $json = JSON->new->canonical->allow_nonref;

my %person = map { $_ => $APP->node_by_name($_, 'user') } qw(root genericdev genericeditor normaluser1), 'Guest User';
my $tomato = $APP->node_by_name('tomato', 'e2node') || $APP->node_by_id($t->node('a page', 'e2node'));

# One of them with these settings, and these columns of their row. They're outside, as looking at a page takes someone
# out of a room that's gone, and that saves them: with these settings, not their own.
sub someone {
    my ($name, $settings, %row) = @_;
    my $row = { %{ $person{$name}->NODEDATA }, level => undef, in_room => 0, %row };
    $row->{vars} = Everything::Settings->to_text({ nodelets => '262', %{ $settings || {} } }) unless $name eq 'Guest User';
    return $APP->get_blessed_node($row);
}
sub state_of {
    my ($user, $node) = @_;
    $node ||= $tomato;
    return Everything::PageState->new(request => Everything::Request->new(user => $user, node => $node), node => $node);
}
sub viewer { return state_of(@_)->viewer_data }
sub page   { return state_of(@_)->page_data({ type => 'test' }) }
sub nodelets { return { nodelets => join ',', map { Everything::Constants->can("NODELET_$_")->() } @_ } }

subtest 'its two halves' => sub {
    no warnings 'redefine';
    local *Everything::Dates::in_words = sub { return 'now' };
    my $all = join ',', @{ $APP->{conf}->supported_nodelets };
    foreach my $who ('Guest User', 'normaluser1', 'root') {
        my $user = sub { return someone($who, { nodelets => $all, oldexp => 0, oldGP => 0 }) };
        my $here;
        foreach my $elsewhere ($person{root}, $APP->node_by_name('Cool Archive', 'superdoc')) {
            # Again if someone wrote a message or came online in between
            my $there;
            foreach (1 .. 5) {
                ($here, $there) = map { $json->encode($_) } viewer($user->()), viewer($user->(), $elsewhere);
                last if $here eq $there;
            }
            is($there, $here, "$who: the same for the viewer on a " . $elsewhere->type->title);
        }
        my $page = page($user->());
        is_deeply([ grep { exists $page->{$_} } keys %{ $json->decode($here) } ], $who eq 'root' ? [ 'developerNodelet' ] : [], '... and the page adds to it');
    }
};

subtest 'the page' => sub {
    my $data = state_of(someone('normaluser1'))->data({ type => 'e2node' });
    is_deeply([ @$data{qw(node_id title nodetype softlink_from)} ], [ $tomato->node_id, $tomato->title, 'e2node', $tomato->node_id ], 'which it is');
    is_deeply([ sort keys %{ $data->{node} } ], [qw(can_bookmark createtime node_id title type)], 'and about it');
    is_deeply([ $data->{contentData}, ${ $data->{reactPageMode} } ], [ { type => 'e2node' }, 1 ], 'with what its controller shows');
    is(page(someone('Guest User'))->{softlink_from}, 0, 'no softlinks for guests');
    is(page(someone('normaluser1'), $person{root})->{softlink_from}, 0, '... or from other pages');
    ok(!exists state_of(someone('normaluser1'))->data->{contentData}, 'only a page of the site has content of its own');

    my $gate = $APP->node_by_name('Everything Finger', 'superdoc');
    is(state_of(someone('normaluser1'), $gate)->data->{contentData}{type}, 'everything_finger', 'and it does');
};

subtest 'who is looking' => sub {
    my $user = viewer(someone('genericeditor', { cools => 4, coolsafety => 1 }, in_room => 0, GP => 100, votesleft => 20, level => 5))->{user};
    is_deeply([ @$user{qw(gp level coolsleft votesleft coolsafety votesafety)} ], [ 100, 5, 4, 20, 1, 0 ], 'an editor');
    is_deeply([ map { ${ $user->{$_} } } qw(editor admin developer guest) ], [ 1, 0, 0, 0 ], '... who is only that');
    is($user->{unreadMessages}, $t->count('message', "for_user=$user->{node_id} AND archive=0"), 'with messages they have not archived');
    is(${ viewer(someone($_))->{user}{developer} }, 1, "$_ counts as a developer") foreach qw(genericdev root);
    is(${ viewer(someone('normaluser1'))->{user}{developer} }, 0, 'normaluser1 does not (#4390)');

    my $guest = viewer(someone('Guest User'))->{user};
    is(${ $guest->{guest} }, 1, 'a guest');
    ok(!exists $guest->{gp} && !exists $guest->{level}, '... has no GP or level');
};

subtest 'the sidebar' => sub {
    my $data = viewer(someone('normaluser1', { nodelets => '263,1916651,2051342', collapsedNodelets => 'signin!vitals!' }));
    is_deeply($data->{nodeletorder}, [ 'new_writeups', 'neglected_drafts' ], 'in its order');
    is($data->{collapsedNodelets}, '!vitals!', 'what is collapsed, without the sign-in box');
    ok(!exists $data->{otherUsersData}, 'an id that has 91 in it is not Other Users');
    ok(!exists $data->{neglectedDrafts}, 'Neglected Drafts is for editors');
    ok(exists viewer(someone('genericeditor', nodelets('NEGLECTEDDRAFTS')))->{neglectedDrafts}, '... and they get it');
    ok(viewer(someone('normaluser1'), $APP->node_by_name('Other Users', 'nodelet'))->{otherUsersData}, 'the page of a nodelet has its data');

    # Somebody's first page: the default sidebar, filled
    my $new = $APP->node_by_id($t->member);
    $new->set_vars({});
    my $first = viewer($APP->node_by_id($new->node_id));
    is(@{ $first->{nodeletorder} }, @{ $APP->{conf}->default_nodelets }, 'a new member has the default sidebar');
    ok($first->{messagesData} && $first->{otherUsersData} && $first->{hasMessagesNodelet}, '... with what is in it, from their first page');
    is(${ $first->{epicenter}{showEpicenterZen} }, 0, '... and no bar in place of the Epicenter');

    my $guest = viewer(someone('Guest User'));
    ok($guest->{coolnodes} && $guest->{staffpicks} && $guest->{newWriteups} && $guest->{recaptcha}, 'what guests get');
    ok(!exists $guest->{epicenter} && !exists $guest->{news}, '... and do not');
    is_deeply([ sort keys %{ $guest->{chatterbox} } ], [qw(borged numborged)], '... with no chatter (#4419)');
};

# Every page and component asks this one who is looking (#5218)
subtest 'the viewer' => sub {
    my $viewer = sub { return $json->decode($json->encode(viewer(@_)->{user})) };
    my %all = %{ $viewer->(someone('normaluser1')) };
    is_deeply([ sort keys %{ $viewer->(someone('Guest User')) } ], [qw(admin chanop developer editor guest in_room node_id title)], 'a guest has a name and no roles');
    is_deeply([ @all{qw(title guest editor admin)} ], [ 'normaluser1', JSON::false, JSON::false, JSON::false ], 'a member');
    is_deeply([ @{ $viewer->(someone('genericeditor')) }{qw(guest editor admin)} ], [ JSON::false, JSON::true, JSON::false ], 'an editor');
    is_deeply([ @{ $viewer->(someone('root')) }{qw(guest editor admin)} ], [ JSON::false, JSON::true, JSON::true ], 'an admin');
    is_deeply([ map { $viewer->(someone('normaluser1', { info_authorsince_off => $_ }))->{info_authorsince_off} } 0, 1 ], [ 0, 1 ],
        'whether writeups leave out how long ago their author was here');

    my %made;
    foreach my $file (glob("$FindBin::Bin/../ecore/Everything/Controller.pm $FindBin::Bin/../ecore/Everything/{Controller,Page}/*.pm")) {
        open(my $in, '<', $file) or die "$file: $!";
        while (<$in>) { $made{$file} = $. if /^\s*(?:viewer|is_guest|is_editor|is_admin)\s*=>/ }
        close($in);
    }
    is_deeply(\%made, {}, 'no page describes the viewer itself');
};

subtest 'a room that is gone' => sub {
    my $member = $t->member;
    $DB->sqlUpdate('user', { in_room => $tomato->node_id }, "user_id=$member");
    my $data = viewer($APP->get_blessed_node($t->fresh($member)));
    is_deeply([ $data->{chatterbox}{roomName}, $data->{user}{in_room} ], [ 'outside', 0 ], 'its members are outside');
    is($t->field('in_room', 'user', "user_id=$member"), 0, '... from then on');
};

subtest 'the Epicenter' => sub {
    my $epicenter = sub { return viewer(@_)->{epicenter} };
    my $user = someone('normaluser1', { oldexp => 100, oldGP => 20, localTimeUse => 1 }, experience => 150, GP => 30, level => 3);
    my $epi = $epicenter->($user);
    is_deeply([ @$epi{qw(experienceGain gpGain helpPage userSettingsId)} ], [ 50, 10, 'Everything2 Help', $APP->{conf}->user_settings ], 'what they gained');
    is_deeply([ @{ $user->VARS }{qw(oldexp oldGP)} ], [ 150, 30 ], '... remembered for the next page');
    is(${ $epi->{localTimeUse} }, 1, 'their own time');
    like($epi->{serverTime}, qr/^\w+day, \w+ \d+, \d{4} at \d+:\d\d:\d\d$/, 'the time, in words');
    is($epi->{localTime}, $epi->{serverTime}, '... the same for them with no offset');

    $user = someone('normaluser1', { nodelets => '263', oldexp => 'garbage', GPoptout => 1 }, experience => 80, GP => 99, level => 1);
    $epi = $epicenter->($user);
    is(${ $epi->{showEpicenterZen} }, 1, 'without the nodelet there is a bar');
    is($epi->{helpPage}, 'E2 Quick Start', 'help for beginners');
    ok(!exists $epi->{$_}, "no $_") foreach qw(experienceGain gpGain localTime);
    is($user->VARS->{oldexp}, 80, 'what was not a number is one now');
    ok(!exists $user->VARS->{oldGP}, 'nothing remembered of GP they opted out of');

    # A remembered 0 is saved as a blank and comes back as "" (#4883)
    $user = someone('normaluser1', { oldexp => 0, oldGP => 0 }, experience => 1, GP => 3);
    is($user->VARS->{oldexp}, '', 'a remembered 0 comes back as a blank');
    is_deeply([ @{ $epicenter->($user) }{qw(experienceGain gpGain)} ], [ 1, 3 ], '... and their first is still a gain');

    $user = someone('normaluser1', {}, experience => 5000, GP => 70);
    $epi = $epicenter->($user);
    ok(!exists $epi->{experienceGain} && !exists $epi->{gpGain}, 'what they had before anything was remembered is not a gain');
    is_deeply([ @{ $user->VARS }{qw(oldexp oldGP)} ], [ 5000, 70 ], '... and is remembered');

    $user = someone('normaluser1', { oldexp => 10, oldGP => 5 }, experience => 4, GP => 5);
    $epi = $epicenter->($user);
    ok(!exists $epi->{experienceGain} && !exists $epi->{gpGain}, 'neither is a loss, or no change');
    is($user->VARS->{oldexp}, 4, '... and it is remembered too');

    my $settings = { oldexp => '-5' };
    my $change = sub { return Everything::Node::user->remembered_change($settings, 'oldexp', @_) };
    is_deeply([ $change->(3), $settings->{oldexp} ], [ 8, 3 ], 'remembered_change, from below 0');
    is_deeply([ $change->(7, 1), $settings->{oldexp} ], [ 4, 3 ], '... keeping the old one');
    $settings->{oldexp} = 'garbage';
    is_deeply([ $change->(7, 1), $settings->{oldexp} ], [ 0, 7 ], '... unless that is no number');
};

subtest 'Statistics' => sub {
    my %needs = map { $_ => $APP->node_by_name("level $_", 'setting')->VARS } qw(experience writeups);
    my $everyone = $APP->node_by_name('hrstats', 'setting')->VARS;
    my $statistics = sub {
        my ($xp, $writeups, %row) = @_;
        return viewer(someone('normaluser1', { %{ nodelets('STATISTICS') }, numwriteups => $writeups, easter_eggs => 2, tokens => 5 },
            experience => $xp, numwriteups => $writeups, GP => 10, karma => 3, sanctity => 1, stars => 0, merit => 4, %row))->{statistics};
    };

    my ($xp, $writeups) = ($needs{experience}{2} + 1, $needs{writeups}{2});
    my $data = $statistics->($xp, $writeups);
    is_deeply($data->{personal}, { xp => $xp, writeups => $writeups, level => 2, xpNeeded => $needs{experience}{3} - $xp, wusNeeded => undef, gp => 10, gpOptout => 0 },
        'at level 2: the XP that level 3 takes');
    is($statistics->($needs{experience}{3}, $writeups)->{personal}{wusNeeded}, $needs{writeups}{3} - $writeups, '... and with that, the writeups');
    is_deeply($data->{fun}, { nodeFu => sprintf('%.1f', $xp / $writeups), goldenTrinkets => 3, silverTrinkets => 1, stars => 0, easterEggs => 2, tokens => 5 }, 'for fun');
    is_deeply($data->{advancement}, { merit => '4.00', lf => '1.0000', devotion => int($writeups * 4 + .5),
        meritMean => $everyone->{mean} || 0, meritStddev => $everyone->{stddev} || 0 }, 'merit');
    is($statistics->($xp, 30, HRLF => 1.5)->{advancement}{lf}, '1.5000', 'their own level factor, from 25 writeups');
};

subtest 'Recent Nodes' => sub {
    my @visited = map { $_->node_id } @person{qw(root genericdev)};
    my $draft = $t->node('not theirs', 'draft');
    my $user = someone('normaluser1', { %{ nodelets('RECENTNODES') }, nodetrail => join ',', $visited[0], $tomato->node_id, @visited, $draft, 999999999, 'x(' });
    is_deeply([ map { $_->{title} } @{ page($user)->{recentNodes} } ], [qw(root genericdev)], 'once each, and only what they may see');
    is($user->VARS->{nodetrail}, join('', map { "$_," } $tomato->node_id, @visited), 'this page is on it from the next one on');

    my $ids = $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM node WHERE type_nodetype=? AND node_id<>? LIMIT 12', undef, $DB->getType('superdoc')->{node_id}, $tomato->node_id);
    is(@{ page(someone('normaluser1', { %{ nodelets('RECENTNODES') }, nodetrail => join ',', @$ids }))->{recentNodes} }, 9, 'nine at most');
};

subtest 'Personal Links' => sub {
    my $links = sub { return page(someone('normaluser1', { %{ nodelets('PERSONALLINKS') }, personal_nodelet => $_[0] }))->{personalLinks} };
    is_deeply($links->('Alpha<br>Beta<br> <br>Gamma'), [qw(Alpha Beta Gamma)], 'without the blanks');
    is_deeply($links->(''), [], 'none');
    is(@{ $links->(join '<br>', 1 .. 25) }, 20, '20 at most');
    is_deeply($links->('short<br>' . 'x' x 1000 . '<br>after'), ['short'], '... and 1000 letters');
};

subtest 'the poll' => sub {
    my $poll = $APP->node_by_id($t->node('a poll', 'e2poll'));
    @{ $poll->NODEDATA }{qw(question doctext e2poll_results poll_status totalvotes poll_author)} = ('Which?', "Red\nGreen\n Blue", '3,5,2', 'current', 10, $t->root);
    no warnings 'redefine';
    local *Everything::Node::e2poll::current = sub { return $poll };

    my $member = $t->member;
    my $shown = sub { return viewer($APP->node_by_id($member), $APP->node_by_name('Current User Poll', 'nodelet'))->{currentPoll} };
    my $data = $shown->();
    is_deeply([ @$data{qw(node_id question author_name totalvotes userVote)} ], [ $poll->node_id, 'Which?', 'root', 10, -1 ], 'before they vote');
    is_deeply([ @$data{qw(options e2poll_results)} ], [ [qw(Red Green Blue)], [ 3, 5, 2 ] ], 'its answers');

    $DB->sqlInsert('pollvote', { pollvote_id => $poll->node_id, voter_user => $member, choice => 0 });
    is($shown->()->{userVote}, 0, 'the first answer is a vote');
    $DB->sqlDelete('pollvote', 'pollvote_id=' . $poll->node_id);

    local *Everything::Node::e2poll::current = sub { return };
    is($shown->(), undef, 'none');
};

subtest 'news, and what is wanted' => sub {
    my $draft = $t->node('unpublished since', 'draft');
    my (%stash, %setting);
    no warnings 'redefine';
    local *Everything::PageState::_stash   = sub { return $stash{ $_[1] } };
    local *Everything::Settings::named  = sub { return $setting{ $_[1] } || {} };

    $stash{frontpagenews} = [ map { { to_node => $_ } } $tomato->node_id, $draft, 999999999 ];
    $stash{coolnodes}     = [ $tomato->node_id, 999999999, { coolwriteups_id => 1 } ];
    my $data = viewer(someone('normaluser1', nodelets(qw(READTHIS MOSTWANTED RANDOMNODES))));
    is_deeply($data->{news}, [ { node_id => $tomato->node_id, title => $tomato->title } ], 'news that is still there');
    is_deeply($data->{coolnodes}, [ $tomato->json_reference, { coolwriteups_id => 1 } ], 'cool writeups: an id is filled in');
    is_deeply([ @$data{qw(staffpicks randomNodes bounties)} ], [ [], undef, [] ], 'nothing yet');

    %setting = ('bounty number' => { 1 => 7 }, 'bounty order' => { map { $_ => "user$_" } 1 .. 3, 5 .. 7 }, outlaws => { user7 => 'a node' }, bounties => { user7 => '5 GP' });
    my $bounties = viewer(someone('normaluser1', nodelets('MOSTWANTED')))->{bounties};
    is_deeply([ map { $_->{requester_name} } @$bounties ], [qw(user7 user6 user5 user3 user2)], 'the latest five bounties (#4367)');
    is_deeply($bounties->[0], { requester_id => undef, requester_name => 'user7', outlaw_nodeshell => 'a node', reward => '5 GP' }, '... with what is wanted');
};

subtest 'Favorite Noders' => sub {
    my ($fan, $author) = map { $t->member } 1 .. 2;
    my $e2node = $t->node('their subject', 'e2node');
    my $writeup = $t->writeup($e2node, $author);
    my $shown = sub { return viewer($APP->node_by_id($fan), $APP->node_by_name('Favorite Noders', 'nodelet'))->{favoriteWriteups} };
    is_deeply($shown->(), [], 'none yet');
    $DB->sqlInsert('links', { from_node => $fan, to_node => $author, linktype => $APP->node_by_name('favorite', 'linktype')->node_id });
    my ($latest) = @{ $shown->() };
    is_deeply([ $latest->{node_id}, $latest->{parent}{node_id}, $latest->{author}{title} ], [ $writeup, $e2node, $t->title($author) ], 'what they wrote');
};

subtest 'Master Control' => sub {
    my $control = sub { return page(someone(@_))->{masterControl} };
    is($control->('normaluser1'), undef, 'not for members');
    my $data = $control->('genericeditor');
    is_deeply([ sort keys %$data ], [qw(adminSearchForm ceSection nodeNotesData)], 'for editors');
    is_deeply([ @{ $data->{adminSearchForm} }{qw(nodeId serverName)} ], [ $tomato->node_id, $APP->{conf}->server_hostname ], '... the search form');
    is($data->{nodeNotesData}{count}, @{ $tomato->editor_notes }, '... the notes');
    ok(!exists $control->('genericeditor', { hidenodenotes => 1 })->{nodeNotesData}, '... unless they hide them');

    my $tools = $control->('root')->{nodeToolsetData};
    is_deeply([ map { ${ $tools->{$_} } } qw(canDelete hasHelp isWriteup preventNuke) ], [ 1, 0, 0, 0 ], 'and for admins');
};

subtest 'the page header' => sub {
    my $e2node = $t->node('the header', 'e2node');
    my $writeup = $t->writeup($e2node, $t->member);
    my $header = sub { return $APP->node_by_id($_[0])->page_header($person{ $_[1] || 'normaluser1' }) };

    is($header->($e2node)->{createdby}{node_id}, $t->field('author_user', 'node', "node_id=$e2node"), 'who made an e2node');
    is_deeply($header->($e2node, 'Guest User'), {}, '... which guests are not told');
    is_deeply($header->($writeup)->{parentLink}, { node_id => $e2node, title => $t->title($e2node), otherWriteupCount => 0 }, 'the way from a writeup to its e2node');
    is_deeply($header->($person{root}->node_id), {}, 'nothing for a user');

    $DB->sqlInsert('links', { from_node => $e2node, to_node => $_->node_id, linktype => $APP->node_by_name('firmlink', 'linktype')->node_id }) foreach $tomato, $person{genericdev};
    $DB->sqlInsert('firmlink_note', { from_node => $e2node, to_node => $tomato->node_id, firmlink_note_text => 'for the fruit' });
    my $links = [ { node_id => $person{genericdev}->node_id, title => 'genericdev', note => '' }, { node_id => $tomato->node_id, title => $tomato->title, note => 'for the fruit' } ];
    is_deeply($header->($e2node)->{firmlinks}, $links, 'firmlinks, by title');
    is_deeply($header->($writeup)->{firmlinks}, $links, '... and on its writeups');
    $DB->sqlDelete('firmlink_note', "from_node=$e2node");

    my ($member, $other) = map { $t->member } 1 .. 2;
    my $same = $DB->insertNode($t->title($member), 'e2node', $person{root}->NODEDATA, undef, 1);
    $t->adopt($same);
    $DB->sqlUpdate('user', { message_forward_to => $other }, "user_id=$member");
    $t->fresh($member);
    is_deeply($header->($same, 'Guest User')->{isAlso}, [ { node_id => $member, type => 'user', forwardTo => { node_id => $other, title => $t->title($other) } } ],
        'what else has its title');
};

$t->nobody_visited;
done_testing();
