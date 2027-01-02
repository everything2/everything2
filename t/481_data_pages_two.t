#!/usr/bin/perl -w

# More pages that loaded their data on the server (see t/480): members' tools and numbers, and small
# staff tools. Each is a pure gate now, whose API answers exactly the people its tool is for.
# Everything goes through the real app as real members; anything written belongs to throwaway ones.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::API::feed_edb;
use Everything::API::xp;
use MockRequest;
use TestRoute;
use TestSeed;
use Everything::Settings;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my %who = (guest => undef, map { $_->[0] => $DB->getNode($_->[1], 'user') }
    [ member => 'normaluser1' ], [ chanop => 'genericchanop' ], [ developer => 'genericdev' ],
    [ editor => 'genericeditor' ], [ admin => 'root' ]);
my @ROLES = qw(guest member chanop developer editor admin);

my (@suspended, @tracked);
END {
    if ($DB) {
        $DB->sqlDelete('suspension', "suspension_user=$_->{node_id}") for @suspended;
        $DB->sqlDelete('nodetracker', "tracker_user=$_->{node_id}") for @tracked;
        TestSeed::cleanup($DB);
    }
}

sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }
# Someone new, who can sign in as the role of the same name
sub person { my ($label, %opts) = @_; return $who{$label} = TestSeed::make_user($DB, $APP, label => $label, password => 'blah', %opts); }
sub set_vars {
    my ($person, %set) = @_;
    my $user = $DB->getNodeById($person->{node_id}, 'force');
    my $vars = Everything::Settings->of($user);
    @$vars{ keys %set } = values %set;
    Everything::Settings->save($user, $vars);
    $DB->updateNode($user, -1);
    return;
}
sub titled { my ($title, $type) = @_; return $DB->getNode($title, $type)->{node_id}; }

# ---- The pages, and who they open for ---------------------------------------

my @MEMBERS = qw(member chanop developer editor admin);
my %OPENS_FOR = (
    everyone => \@ROLES,
    members  => \@MEMBERS,
    editors  => [qw(editor admin)],
    chanops  => [qw(chanop admin)],
    admins   => ['admin'],
);

# title => [who the page opens for, its type, its API (unless it needs none), who that answers if not the same]
my %PAGES = (
    'Create Room'       => [ members  => 'create_room',      '/api/chatroom/may_create_room' ],
    'Decloaker'         => [ members  => 'decloaker' ],
    'E2 Bouncer'        => [ everyone => 'e2_bouncer',       '/api/bouncer/rooms', 'chanops' ],
    'Edit weblog menu'  => [ members  => 'edit_weblog_menu', '/api/weblogmenu' ],
    'feed EDB'          => [ admins   => 'feed_edb',         '/api/feed_edb' ],
    'Node Tracker'      => [ members  => 'node_tracker',     '/api/node_tracker' ],
    'Recalculate XP'    => [ members  => 'recalculate_xp',   '/api/xp/stats' ],
    'Sanctify user'     => [ members  => 'sanctify_user',    '/api/sanctify/status' ],
    'super mailbox'     => [ everyone => 'super_mailbox',    '/api/super_mailbox', 'editors' ],
    'The Costume Shop'  => [ members  => 'the_costume_shop', '/api/costumes/shop' ],
    'Websterbless'      => [ editors  => 'websterbless',     '/api/websterbless' ],
    'Everything2 User Relations: e2contact and chanops' => [ editors => 'user_relations', '/api/user_relations' ],
);

my $types = join ',', map { $DB->getType($_)->{node_id} } qw(superdoc restricted_superdoc oppressor_superdoc);

subtest 'each page opens for who it always did, and sends nothing but its type' => sub {
    for my $title (sort keys %PAGES) {
        my ($audience, $type) = @{ $PAGES{$title} };
        my $id = $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title) . " AND type_nodetype IN ($types)");
        my @opened;
        for my $role (@ROLES) {
            my $data = ask($role => "/api/pagestate?node_id=$id")->{contentData} or next;
            next if $data->{type} eq 'permission_denied';
            push @opened, $role;
            is_deeply($data, { type => $type }, "$title sends a $role its type") if $role eq $OPENS_FOR{$audience}[0];
        }
        is_deeply(\@opened, $OPENS_FOR{$audience}, "  and is for $audience");
    }
};

subtest 'each API answers the people its tool is for' => sub {
    for my $title (sort keys %PAGES) {
        my ($audience, undef, $api, $answers) = @{ $PAGES{$title} };
        next unless $api;
        $answers ||= $audience;
        my (@answered, @odd);
        for my $role (@ROLES) {
            my $r = ask($role => $api);
            push @odd, "$role: " . $route->status if $route->status != 200;
            if   ($r->{success}) { push @answered, $role }
            else                 { push @odd, "$role: more than a message" if join(' ', sort keys %$r) ne 'error success' }
        }
        is_deeply(\@answered, $OPENS_FOR{$answers}, "$api is for $answers");
        is_deeply(\@odd, [], '  answering 200 with only a message to the rest');
    }
};

# ---- What they answer -------------------------------------------------------

subtest 'node tracker: looking saves nothing' => sub {
    my $new = person('dqtrack', experience => 100);
    push @tracked, $new;
    my $id    = $new->{node_id};
    my $saved = sub { return $DB->sqlSelect('COUNT(*)', 'nodetracker', "tracker_user=$id") };
    my $page  = titled('Node Tracker', 'superdoc');

    ask(dqtrack => "/api/pagestate?node_id=$page");
    my $first = ask(dqtrack => '/api/node_tracker');
    is($first->{last_update}, 'never', 'someone new has never updated');
    is($first->{stats}{xp}{current}, 100, '  and sees their numbers');
    is(ask(dqtrack => '/api/node_tracker/update')->{error}, 'This only answers POST', 'a GET of the update is refused');
    is($saved->(), 0, '  and nothing at all was saved');

    # What a first visit used to leave behind
    $DB->sqlInsert('nodetracker', { tracker_user => $id, tracker_data => 'data' });
    is_deeply(ask(dqtrack => '/api/node_tracker'), $first, 'someone who visited before without updating sees the same');
    $DB->sqlDelete('nodetracker', "tracker_user=$id");

    my $r = $route->post($new, '/api/node_tracker/update', {});
    ok($r->{success} && $r->{last_update} ne 'never', 'the first update saves') or diag explain $r;
    is($saved->(), 1, '  one row');

    $DB->sqlUpdate('user', { experience => 130 }, "user_id=$id");
    is(ask(dqtrack => '/api/node_tracker')->{stats}{xp}{diff}, 30, 'after that, what changed since') for 1, 2;
    is($route->post($new, '/api/node_tracker/update', {})->{success}, 1, 'and updating again');
    is(ask(dqtrack => '/api/node_tracker')->{stats}{xp}{diff}, 0, '  starts over');
    is($saved->(), 1, '  in the same row');
};

subtest 'user relations: the members of both groups' => sub {
    my $r = ask(editor => '/api/user_relations');
    for my $name (qw(e2contact chanops)) {
        my $group = $DB->getNode($name, 'usergroup');
        my $ids = $group ? $DB->{dbh}->selectcol_arrayref('SELECT nodegroup.node_id FROM nodegroup JOIN node ON node.node_id=nodegroup.node_id WHERE nodegroup_id=? ORDER BY orderby', undef, $group->{node_id}) : [];
        is_deeply([ map { $_->{node_id} } @{ $r->{"${name}_members"} } ], $ids, "$name lists its members");
        is($r->{"${name}_node_id"}, $group ? $group->{node_id} : undef, '  and links the group');
    }
    ok((grep { $_->{title} eq 'genericchanop' } @{ $r->{chanops_members} }), 'by name');
};

subtest 'websterbless' => sub {
    my $webster = titled('Webster 1913', 'user');
    my $r = ask(editor => '/api/websterbless');
    is($r->{webster_id}, $webster, "Webster 1913's id");
    is($r->{msg_count}, $DB->sqlSelect('COUNT(*)', 'message', "for_user=$webster"), '  and how many messages they have');
};

subtest 'recalculate xp: who may, and why not' => sub {
    my $xp = Everything::API::xp->new;
    my $old = $who{admin}{node_id};    # members are told apart by node_id, so nobody made here is old enough
    for ([ '', $old, '' ], [ already_done => $old, 'hasRecalculated=1' ], [ joined_later => $who{member}{node_id}, '' ]) {
        my ($state, $id, $vars) = @$_;
        my $r = $xp->get_stats(MockRequest->new(is_guest_flag => 0, node_id => $id, title => 'someone', nodedata => { node_id => $id, title => 'someone', vars => $vars }))->[1];
        is($r->{ineligibleState}, $state, $state || 'someone from before who has not');
        is(${ $r->{canRecalculate} }, $state ? 0 : 1, '  and whether they can');
    }
    my $me = person('dqxp', experience => 500);
    my $r  = ask(dqxp => '/api/xp/stats');
    is("$r->{username}: $r->{currentXP} XP", "$me->{title}: 500 XP", 'a member gets their own numbers');
};

subtest 'super mailbox: the boxes a group may read' => sub {
    my $setting = $DB->getNode('bot inboxes', 'setting');
    my $boxes   = Everything::Settings->of($setting);
    my @known   = sort { lc($a) cmp lc($b) } grep { $DB->getNode($_, 'user') } keys %$boxes;
    is_deeply([ map { $_->{username} } @{ ask(editor => '/api/super_mailbox')->{bots} } ], \@known, 'an editor sees them all');

    # The same setting, as if every box but the first were the chanops'
    my ($staff, @theirs) = @known;
    my $of = \&Everything::Settings::of;
    no warnings 'redefine';
    local *Everything::Settings::of = sub {
        return { $staff => 'gods', map { $_ => 'chanops' } @theirs } if ref $_[1] && ($_[1]{node_id} // 0) == $setting->{node_id};
        goto &$of;
    };
    my $r = ask(chanop => '/api/super_mailbox');
    is_deeply([ map { $_->{username} } @{ $r->{bots} } ], \@theirs, "someone in a box's group sees that box, and no other");
    is_deeply([ map { $_->{message_count} } @{ $r->{bots} } ], [ map { $DB->sqlSelect('COUNT(*)', 'message', 'for_user=' . titled($_, 'user')) } @theirs ], '  and its count');
    is(ask(member => '/api/super_mailbox')->{error}, 'Restricted area. You are not allowed in here. Leave now or suffer the consequences.', 'anyone else is sent away');

    my $getNode = \&Everything::NodeBase::getNode;
    local *Everything::NodeBase::getNode = sub { return if ($_[1] // '') eq 'bot inboxes'; goto &$getNode; };
    is(ask(editor => '/api/super_mailbox')->{error}, 'Configuration error: bot inboxes setting not found', 'without the setting it says so');
};

subtest 'feed edb: the count is always a number' => sub {
    my $edb = Everything::API::feed_edb->new;
    for ([ undef, 0 ], [ ' ', 0 ], [ '7', 7 ], [ '-2', -2 ]) {
        my ($stored, $shown) = @$_;
        my $r = $edb->borg_count(MockRequest->new(is_guest_flag => 0, is_admin_flag => 1, vars => { numborged => $stored }));
        is($r->[1]{current_count}, $shown, defined $stored ? "'$stored' is $shown" : "nothing is $shown");
    }
};

subtest 'e2 bouncer: every room' => sub {
    # Other tests make and remove rooms meanwhile: the ones there before and after are the ones that must be listed
    my $there = sub { return @{ $DB->{dbh}->selectcol_arrayref('SELECT title FROM node WHERE type_nodetype=' . $DB->getType('room')->{node_id}) } };
    my %before = map { $_ => 1 } $there->();
    my $rooms  = ask(chanop => '/api/bouncer/rooms')->{rooms};
    my %listed = map { $_->{title} => 1 } @$rooms;
    my @stayed = grep { $before{$_} } $there->();
    ok(scalar @stayed, 'there are some');
    is_deeply([ grep { !$listed{$_} } @stayed ], [], 'all of them');
    is_deeply([ map { lc $_->{title} } @$rooms ], [ sort map { lc $_->{title} } @$rooms ], '  by title');
};

subtest 'create room: who may' => sub {
    my $new = person('dqroom');
    my $r = ask(dqroom => '/api/chatroom/may_create_room');
    is_deeply($r, { success => 1, can_create => 0, is_suspended => 0, required_level => $Everything::CONF->create_room_level, user_level => $APP->get_blessed_node($new)->level }, 'someone new may not');
    push @suspended, $new;
    $DB->sqlInsert('suspension', { suspension_user => $new->{node_id}, suspendedby_user => $who{admin}{node_id}, suspension_sustype => titled('room', 'sustype') });
    is(ask(dqroom => '/api/chatroom/may_create_room')->{is_suspended}, 1, 'and a suspension shows');
    is(ask($_ => '/api/chatroom/may_create_room')->{can_create}, 1, "$_: always may") for qw(chanop admin);
};

subtest 'costume shop' => sub {
    my %gp = (dqpoor => 29, dqrich => 30);
    person($_, GP => $gp{$_}) for sort keys %gp;
    set_vars($who{dqrich}, costume => 'Pirate');
    my $open = Everything::Dates->is_halloween ? 1 : 0;
    for ([ dqpoor => 30, '', 0, 0 ], [ dqrich => 30, 'Pirate', 1, 1 ]) {
        my ($label, $cost, $costume, $has, $can) = @$_;
        my $r = ask($label => '/api/costumes/shop');
        is_deeply([ map { ref $r->{$_} ? 0 + ${ $r->{$_} } : $r->{$_} } qw(isHalloween costumeCost currentCostume hasCostume canAfford) ], [ $open, $cost, $costume, $has, $can ], "$gp{$label} GP" . ($costume ? ', dressed' : ''));
    }
    my $r = ask(admin => '/api/costumes/shop');
    ok($r->{costumeCost} == 0 && $r->{canAfford}, 'admins pay nothing');
};

subtest 'weblog menu' => sub {
    my $me   = person('dqlog');
    my $gods = titled('gods', 'usergroup');
    is_deeply(ask(dqlog => '/api/weblogmenu')->{weblogs}, [], 'nothing for someone with no weblogs');
    no warnings 'redefine';    ## no critic (ProhibitNoWarnings)
    local *Everything::Node::user::weblog_ids = sub { return [ 165580, $gods, 999999999 ] };
    set_vars($me, "hide_weblog_$gods" => 1, nameifyweblogs => 1);
    my $r = ask(dqlog => '/api/weblogmenu');
    is_deeply([ map { "$_->{node_id} $_->{staticTitle} " . ($_->{hidden} ? 'hidden' : 'shown') } @{ $r->{weblogs} } ], [ '165580 News shown', "$gods gods hidden" ],
        'theirs, less one that is gone');
    ok($r->{nameifyWeblogs}, '  under their -ify names');
    my $names = Everything::Settings->named('webloggables');
    is_deeply([ map { $_->{dynamicTitle} } @{ $r->{weblogs} } ], [ $names->{165580} || 'News', $names->{$gods} || 'gods' ], '  which come from the setting');
};

done_testing;
