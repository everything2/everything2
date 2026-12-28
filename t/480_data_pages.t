#!/usr/bin/perl -w

# Pages that loaded their data on the server: staff lists and tools, and members' own numbers. Each is
# a pure gate now, whose API answers exactly the people the page opens for.
# Everything goes through the real app as real members; anything written belongs to throwaway ones.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use TestRoute;
use TestSeed;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my %who = (guest => undef, map { $_->[0] => $DB->getNode($_->[1], 'user') }
    [ member => 'normaluser1' ], [ chanop => 'genericchanop' ], [ developer => 'genericdev' ],
    [ editor => 'genericeditor' ], [ admin => 'root' ]);
my @ROLES = qw(guest member chanop developer editor admin);
my $STAMP = "$$ " . time;
# Old and hidden, so other tests' New Writeups don't fill with them
my %UNSEEN = (publishtime => '2000-01-01 00:00:00', notnew => 1);

my (@made, %rows);
END {
    if ($DB) {
        for my $table (keys %rows) { $DB->sqlDelete($table, $_) for @{ $rows{$table} } }
        for my $id (@made) {
            my $node = $DB->getNodeById($id, 'force');
            $DB->nukeNode($node, -1, 1, 1) if $node;
        }
        TestSeed::cleanup($DB);
    }
}

sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }
# Someone new, who can sign in as the role of the same name
sub person { my ($label, %opts) = @_; return $who{$label} = TestSeed::make_user($DB, $APP, label => $label, password => 'blah', %opts); }
sub make { my ($title, $type, $author, $data) = @_; my $id = $DB->insertNode("$title $STAMP", $type, $DB->getNodeById($author->{node_id}), $data || {}, 1); push @made, $id; return $id; }
# A row to delete again at the end, found by its id column
sub row { my ($table, $column, %row) = @_; $DB->sqlInsert($table, \%row); push @{ $rows{$table} }, "$column=" . $DB->quote($row{$column}); return; }
sub set_vars {
    my ($person, %set) = @_;
    my $user = $DB->getNodeById($person->{node_id}, 'force');
    my $vars = $APP->getVars($user);
    @$vars{ keys %set } = values %set;
    Everything::setVars($user, $vars);
    $DB->updateNode($user, -1);
    return;
}
sub mine { my ($person, $key, $list) = @_; return grep { $_->{$key} == $person->{node_id} } @$list; }

# ---- The pages, and who they open for ---------------------------------------

my %OPENS_FOR = (
    members => [qw(member chanop developer editor admin)],
    editors => [qw(editor admin)],
    admins  => ['admin'],
);

# title => [who for, its type, its API (unless it needs none), what the page sends besides its type]
my %PAGES = (
    'Drafts for Review'                 => [ members => 'drafts_for_review',      '/api/drafts_for_review' ],
    'E2 Penny Jar'                      => [ members => 'e2_penny_jar',           '/api/e2_penny_jar' ],
    "Everything's Obscure Writeups"     => [ members => 'everything_s_obscure_writeups', '/api/obscure_writeups' ],
    'Go Outside'                        => [ members => 'go_outside' ],
    'My Recent Writeups'                => [ members => 'my_recent_writeups',     '/api/my_recent_writeups' ],
    'Pit of Abomination'                => [ members => 'pit_of_abomination',     '/api/userinteractions/' ],
    'Random Nodeshells'                 => [ members => 'random_nodeshells',      '/api/nodeshells/random' ],
    'Voting Oracle'                     => [ members => 'voting_oracle',          '/api/voting_oracle' ],
    'Wheel of Surprise'                 => [ members => 'wheel_of_surprise' ],
    'Your filled nodeshells'            => [ members => 'your_filled_nodeshells', '/api/nodeshells/filled' ],
    'Recalculated Users'                => [ editors => 'recalculated_users',     '/api/xp/recalculated' ],
    'Recent Users'                      => [ editors => 'recent_users',           '/api/recent_users' ],
    'What does what'                    => [ editors => 'what_does_what',         '/api/what_does_what' ],
    'Your insured writeups'             => [ editors => 'your_insured_writeups',  '/api/your_insured_writeups' ],
    'Create Node'                       => [ admins  => 'create_node',            '/api/nodetypes' ],
    'GP Optouts'                        => [ admins  => 'gp_optouts',             '/api/admin/users/gp_optouts' ],
    'IP Blacklist'                      => [ admins  => 'ip_blacklist',           '/api/ip_blacklist/list' ],
    'Klaproth Van Lines'                => [ admins  => 'klaproth_van_lines' ],
    'Mass IP Blacklister'               => [ admins  => 'mass_ip_blacklister',    '/api/ip_blacklist/list' ],
    'New user images'                   => [ admins  => 'new_user_images',        '/api/userimages' ],
    'Node Forbiddance'                  => [ admins  => 'node_forbiddance',       '/api/nodeforbiddance' ],
    'Nodetype Changer'                  => [ admins  => 'nodetype_changer',       '/api/nodetypes' ],
    'Usergroup Attendance Monitor'      => [ admins  => 'usergroup_attendance_monitor', '/api/usergroup_attendance_monitor' ],
    'Usergroup Message Archive Manager' => [ admins  => 'usergroup_message_archive_manager', '/api/usergroup_message_archive_manager' ],
    'Users with Infravision'            => [ admins  => 'users_with_infravision', '/api/admin/users/infravision' ],
    'viewvars'                          => [ admins  => 'show_user_vars', undef, { viewvars_mode => 1 } ],
);

my $types = join ',', map { $DB->getType($_)->{node_id} } qw(superdoc superdocnolinks restricted_superdoc oppressor_superdoc);
my %page_id = map { $_ => $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($_) . " AND type_nodetype IN ($types)") } keys %PAGES;

subtest 'each page opens for who it always did, and sends nothing but its type' => sub {
    for my $title (sort keys %PAGES) {
        my ($audience, $type, undef, $also) = @{ $PAGES{$title} };
        my @opened;
        for my $role (@ROLES) {
            my $data = ask($role => "/api/pagestate?node_id=$page_id{$title}")->{contentData} or next;
            next if $data->{type} eq 'permission_denied';
            push @opened, $role;
            is_deeply($data, { type => $type, %{ $also || {} } }, "$title sends a $role its type") if $role eq $OPENS_FOR{$audience}[0];
        }
        is_deeply(\@opened, $OPENS_FOR{$audience}, "  and is for $audience");
    }
};

subtest 'each API answers the same people' => sub {
    for my $title (sort keys %PAGES) {
        my ($audience, undef, $api) = @{ $PAGES{$title} };
        next unless $api;
        my (@answered, @odd);
        for my $role (@ROLES) {
            next if $role eq 'guest' && $api eq '/api/userinteractions/';    # still a 401 (#3768)
            my $r = ask($role => $api);
            push @odd, "$role: " . $route->status if $route->status != 200;
            if   ($r->{success}) { push @answered, $role }
            else                 { push @odd, "$role: more than a message" if join(' ', sort keys %$r) ne 'error success' }
        }
        is_deeply(\@answered, $OPENS_FOR{$audience}, "$api is for $audience");
        is_deeply(\@odd, [], '  answering 200 with only a message to the rest');
    }
};

# ---- What they answer -------------------------------------------------------

subtest 'go outside' => sub {
    my $room = $DB->getNode('Noders Nursery', 'room') || $DB->getNodeById($DB->sqlSelect('node_id', 'node', 'type_nodetype=' . $DB->getType('room')->{node_id}, 'LIMIT 1'));
    my $go   = sub { return $route->post($who{ $_[0] }, '/api/chatroom/go_outside') };
    my $put  = sub { $APP->get_blessed_node($DB->getNodeById($_[0]{node_id}, 'force'))->change_room($room->{node_id}); return };
    my $in   = sub { return join '/', $DB->sqlSelect('in_room', 'user', "user_id=$_[0]{node_id}"), $DB->sqlSelect('room_id', 'room', "member_user=$_[0]{node_id}") // 'nowhere' };

    my ($free, $locked) = (person('dpfree'), person('dplock'));
    $put->($_) for $free, $locked;
    is($in->($free), "$room->{node_id}/$room->{node_id}", 'someone in a room');
    ask(dpfree => "/api/pagestate?node_id=$page_id{'Go Outside'}");
    is($in->($free), "$room->{node_id}/$room->{node_id}", '  looking at the page moves nobody');
    is(ask(dpfree => '/api/chatroom/go_outside')->{success}, 0, '  nor does a GET');
    is($in->($free), "$room->{node_id}/$room->{node_id}", '    they are where they were');
    my $r = $go->('dpfree');
    ok($r->{success} && $r->{room_name} eq 'outside', '  a POST does');
    is($in->($free), '0/0', '    they are outside');
    is($r->{otherUsersData}{currentRoomId}, 0, '    and the sidebar it sends is for outside');

    set_vars($locked, lockedin => time + 600);
    is_deeply($go->('dplock'), { success => 0, locked_in => 1, remaining_time => 10, error => 'You cannot change rooms for 10 minutes.' }, 'someone locked in is told for how long');
    is($in->($locked), "$room->{node_id}/$room->{node_id}", '  and stays');
    set_vars($locked, lockedin => time - 1);
    ok($go->('dplock')->{success}, '  until it runs out');

    $put->($locked);
    row(suspension => suspension_user => suspension_user => $locked->{node_id}, suspendedby_user => $who{admin}{node_id}, suspension_sustype => $DB->getNode('changeroom', 'sustype')->{node_id});
    is_deeply($go->('dplock'), { success => 0, locked_in => 1, error => 'You are locked here indefinitely' }, 'so is someone suspended from changing rooms');
    is($in->($locked), "$room->{node_id}/$room->{node_id}", '  who stays too');

    is_deeply($go->('guest'), { success => 0, error => 'Login required' }, 'a guest goes nowhere');
};

subtest 'drafts for review' => sub {
    my $author = person('dpdraft');
    my $review = $DB->getNode('review', 'publication_status')->{node_id};
    my $note = sub { my ($id, $by, $text, $when) = @_; row(nodenote => nodenote_nodeid => nodenote_nodeid => $id, noter_user => $by, notetext => $text, timestamp => $when) };
    my %id;
    for ([ noted => '2001-01-01 00:00:00' ], [ fresh => '2001-01-02 00:00:00' ], [ private => '2001-01-03 00:00:00' ]) {
        my ($name, $asked) = @$_;
        $id{$name} = make("dp $name", 'draft', $author);
        $DB->sqlUpdate('draft', { publication_status => $name eq 'private' ? 0 : $review }, "draft_id=$id{$name}");
        $note->($id{$name}, 0, 'review requested', $asked);
    }
    $note->($id{noted}, $who{editor}{node_id}, 'before it was asked', '2000-12-31 00:00:00');
    $note->($id{noted}, $who{editor}{node_id}, 'one', '2001-02-01 00:00:00');
    $note->($id{noted}, $who{editor}{node_id}, 'root[user]: two', '2001-02-02 00:00:00');

    my $ours = sub { return [ grep { $_->{author_id} == $author->{node_id} } @{ ask($_[0] => '/api/drafts_for_review')->{drafts} } ] };
    my %by    = (author => $author->{title}, author_id => $author->{node_id});
    my @noted = (title => "dp noted $STAMP", publishtime => '2001-01-01 00:00:00');
    my @fresh = (title => "dp fresh $STAMP", publishtime => '2001-01-02 00:00:00');
    is_deeply($ours->('member'), [ { %by, @noted }, { %by, @fresh } ], 'a member sees what waits, longest first, and no notes');
    is_deeply($ours->('editor'), [ { %by, @fresh, notecount => 0, latestnote => '' },
        { %by, @noted, notecount => 2, latestnote => '2001-02-02 00:00:00: root: two' } ], 'an editor sees the notes since, and the ones without first');

    no warnings 'redefine';
    my $getNode = \&Everything::NodeBase::getNode;
    local *Everything::NodeBase::getNode = sub { return if ($_[2] // '') eq 'publication_status'; goto &$getNode; };
    is_deeply(ask(editor => '/api/drafts_for_review'), { success => 0, error => 'Review publication status not found' }, 'and without that status, it says so');
};

subtest 'your own numbers' => sub {
    my ($writer, $voter) = (person('dpwrite'), person('dpvote'));
    is(ask(dpwrite => '/api/my_recent_writeups')->{writeup_count}, 0, 'no writeups');
    my ($new, $old) = map { make("dp $_ writeup", 'writeup', $writer, {%UNSEEN}) } qw(new old);
    $DB->sqlUpdate('writeup', { -publishtime => 'NOW() - INTERVAL 11 MONTH' }, "writeup_id=$new");
    $DB->sqlUpdate('writeup', { -publishtime => 'NOW() - INTERVAL 13 MONTH' }, "writeup_id=$old");
    is(ask(dpwrite => '/api/my_recent_writeups')->{writeup_count}, 1, 'one this year, and one before it');

    is_deeply(ask(dpvote => '/api/voting_oracle'), { success => 1, no_votes => 1, is_level_zero => 1 }, 'no votes');
    $DB->sqlInsert('vote', { vote_id => $_->[0], voter_user => $voter->{node_id}, weight => $_->[1] }) for [ $new, 1 ], [ $old, -1 ], [ $page_id{'Go Outside'}, 1 ];
    push @{ $rows{vote} }, "voter_user=$voter->{node_id}";
    my $r = ask(dpvote => '/api/voting_oracle');
    is_deeply([ @$r{qw(vote_count upvote_count downvote_count percent_upvotes)} ], [ 3, 2, 1, '66.667' ], 'three votes, two up');
    ok($r->{percent_of_all_votes} > 0 && $r->{percent_of_all_votes} <= 100 && $r->{percent_writeups_voted} > 0, '  and what share they are');

    my $jar = $APP->getVars($DB->getNode('penny jar', 'setting'))->{1} || 0;
    like(ask(member => '/api/e2_penny_jar')->{pennies_in_jar}, qr/\A\d+\z/, "pennies in the jar (about $jar)");
};

subtest 'nodeshells' => sub {
    my ($maker, $other) = (person('dpshell'), person('dpfill'));
    my %id = map { $_ => make("dp $_", 'e2node', $maker) } qw(filled mine empty);
    $DB->sqlUpdate('e2node', { createdby_user => $maker->{node_id} }, "e2node_id=$_") for values %id;
    for ([ filled => $other ], [ mine => $maker ]) {
        my ($node, $author) = @$_;
        my $wu = make("dp $node writeup", 'writeup', $author, {%UNSEEN});
        $DB->sqlUpdate('writeup', { parent_e2node => $id{$node} }, "writeup_id=$wu");
        row(nodegroup => nodegroup_id => nodegroup_id => $id{$node}, nodegroup_rank => 0, node_id => $wu, orderby => 0);
    }
    is_deeply(ask(dpshell => '/api/nodeshells/filled'), { success => 1, nodeshells => [ { node_id => $id{filled}, title => "dp filled $STAMP" } ] },
        'the ones someone else filled');
    is_deeply(ask(dpfill => '/api/nodeshells/filled')->{nodeshells}, [], '  not the ones you filled');

    # Among so few ids, 1200 picks find everything there is: a shell, one with a firmlink, one with a writeup
    my ($shell, $linked, $full) = grep { !$DB->sqlSelect('COUNT(*)', 'node', "node_id=$_") } 5, 6, 10, 11, 12, 17;
    row(node => node_id => node_id => $_, type_nodetype => $DB->getType('e2node')->{node_id}, title => "dp low $_ $STAMP") for $shell, $linked, $full;
    row(links => from_node => from_node => $linked, to_node => $id{mine}, linktype => $DB->getNode('firmlink', 'linktype')->{node_id});
    row(nodegroup => nodegroup_id => nodegroup_id => $full, nodegroup_rank => 0, node_id => $id{mine}, orderby => 0);
    no warnings 'redefine';
    my $select = \&Everything::NodeBase::sqlSelect;
    local *Everything::NodeBase::sqlSelect = sub { return 20 if $_[1] eq 'MAX(node_id)'; goto &$select; };
    is_deeply(ask(member => '/api/nodeshells/random'), { success => 1, num_searched => 1200, nodeshells => [ { node_id => $shell, title => "dp low $shell $STAMP" } ] },
        'at random: only real nodeshells');
};

subtest 'obscure writeups' => sub {
    my $list = ask(member => '/api/obscure_writeups')->{writeups};
    ok(@$list > 0 && @$list <= 5, 'a few of them');
    is(scalar(grep { $DB->sqlSelect('reputation', 'node', "node_id=$_->{node_id}") } @$list), 0, '  with no reputation');
    is(scalar(grep { !length($_->{parent_title} // '') || !length($_->{author} // '') } @$list), 0, '  each with its node and author');
};

subtest 'who is blocked' => sub {
    my ($grump, $pest) = (person('dpgrump'), person('dppest'));
    $APP->node_by_id($grump->{node_id})->set_message_ignore($pest->{node_id}, 1);
    my $r = ask(dpgrump => '/api/userinteractions/');
    is_deeply([ map { $_->{title} } @{ $r->{blocked_users} } ], [ $pest->{title} ], 'your own list');
};

subtest 'staff lists of members' => sub {
    my $someone = person('dpsome', experience => 50, GP => 7);
    my %is      = (title => $someone->{title}, level => 0);
    my %list    = (
        '/api/xp/recalculated'         => [ editor => node_id => hasRecalculated => { %is, node_id => $someone->{node_id}, xp => 50 } ],
        '/api/admin/users/infravision' => [ admin  => user_id => infravision     => { %is, user_id => $someone->{node_id}, gp => 7 } ],
        '/api/admin/users/gp_optouts'  => [ admin  => user_id => GPoptout        => { %is, user_id => $someone->{node_id}, gp => 7 } ],
    );
    for my $api (sort keys %list) {
        my ($role, $key, $var, $shown) = @{ $list{$api} };
        is(scalar(mine($someone, $key => ask($role => $api)->{users})), 0, "$api hasn't got them");
        set_vars($someone, $var => 1);
        my $users = ask($role => $api)->{users};
        my ($them) = mine($someone, $key => $users);
        $shown->{level} = $APP->get_blessed_node($DB->getNodeById($someone->{node_id}))->level + 0;
        is_deeply($them, $shown, '  and then has');
        is_deeply([ map { lc $_->{title} } @$users ], [ sort map { lc $_->{title} } @$users ], '  by name');
    }

    my ($shown_op, $hidden_op, $away) = (person('dpseen', online => 1), person('dphide', online => 1), person('dpaway', lasttime => '2001-01-01 00:00:00'));
    no warnings 'redefine';
    my ($in_group, $getParameter) = (\&Everything::Node::user::in_group, \&Everything::Application::getParameter);
    my %op = map { $_->{node_id} => 1 } $shown_op, $hidden_op;
    local *Everything::Node::user::in_group      = sub { return 1 if $_[1] eq 'Content Editors' && $op{ $_[0]->node_id }; goto &$in_group; };
    local *Everything::Application::getParameter = sub { return 1 if ref $_[1] && $_[2] eq 'hide_chatterbox_staff_symbol' && $_[1]{node_id} == $hidden_op->{node_id}; goto &$getParameter; };
    my $recent = ask(editor => '/api/recent_users')->{users};
    my %flags  = (is_admin => 0, is_chanop => 0);
    is_deeply([ mine($shown_op,  user_id => $recent) ], [ { %flags, user_id => $shown_op->{node_id}, username => $shown_op->{title}, is_editor => 1 } ], 'an editor who was here today');
    is_deeply([ mine($hidden_op, user_id => $recent) ], [ { %flags, user_id => $hidden_op->{node_id}, username => $hidden_op->{title}, is_editor => 0 } ], '  and one who hides it');
    is_deeply([ mine($away, user_id => $recent) ], [], '  not someone long gone');
};

subtest 'usergroups' => sub {
    my ($away, $here) = (person('dpgone', lasttime => '2001-01-01 00:00:00'), person('dphere', online => 1));
    my ($club, $quiet) = map { my $id = make("dp $_", 'usergroup', $who{admin}); $DB->insertIntoNodegroup($DB->getNodeById($id), -1, [ $away->{node_id}, $here->{node_id} ]); $id } qw(club quiet);
    $APP->node_by_id($away->{node_id})->set_message_ignore($quiet, 1);

    my $list = ask(admin => '/api/usergroup_attendance_monitor')->{inactive_users};
    my ($them) = mine($away, user_id => $list);
    is($them->{user_title}, $away->{title}, 'someone away for years');
    is_deeply([ map { [ @$_{qw(group_title is_ignored)} ] } sort { $a->{group_id} <=> $b->{group_id} } @{ $them->{groups} } ],
        [ [ "dp club $STAMP", 0 ], [ "dp quiet $STAMP", 1 ] ], '  their groups, and which they ignore');
    is(scalar(mine($here, user_id => $list)), 0, '  not someone who was just here');

    my $archives = sub { my ($g) = grep { $_->{group_id} == $club } @{ ask(admin => '/api/usergroup_message_archive_manager')->{usergroups} }; return $g };
    is_deeply($archives->(), { group_id => $club, group_title => "dp club $STAMP", is_archiving => 0 }, 'a group that keeps no archive');
    $route->post($who{admin}, '/api/usergroup_message_archive_manager/apply', { changes => [ { group_id => $club, action => 2 } ] });
    is($archives->()->{is_archiving}, 1, '  and then does');
};

subtest 'admin tools' => sub {
    my $target = person('dpbad', password => 'blah');
    row(nodelock => nodelock_node => nodelock_node => $target->{node_id}, nodelock_user => $who{admin}{node_id}, nodelock_reason => 'see [Everything FAQ]');
    my ($lock) = mine($target, user_id => ask(admin => '/api/nodeforbiddance')->{forbidden_users});
    is_deeply([ @$lock{qw(user_title forbidder_title)} ], [ $target->{title}, 'root' ], 'who is forbidden, and by whom');
    like($lock->{reason}, qr{\Asee <a [^>]*>Everything FAQ</a>\z}, '  and why, with its links');

    $DB->sqlUpdate('user', { imgsrc => "/$target->{title}.jpg" }, "user_id=$target->{node_id}");
    $DB->{cache}->incrementGlobalVersion($DB->getNodeById($target->{node_id}, 'force'));
    row(newuserimage => newuserimage_id => newuserimage_id => $target->{node_id});
    my ($image) = mine($target, userId => ask(admin => '/api/userimages')->{images});
    is($image->{userName}, $target->{title}, 'a new picture');
    is($image->{imageUrl}, $APP->homenode_image_url("/$target->{title}.jpg"), '  and where it is');

    my %type = map { $_->{title} => $_ } @{ ask(admin => '/api/nodetypes')->{nodetypes} };
    is($type{e2node}{node_id}, $DB->getType('e2node')->{node_id}, 'every nodetype');
    ok($type{setting}{permanent_cache} && !$type{e2node}{permanent_cache}, '  and which are always in memory');

    my %sections = map { my $role = $_; $role => { map { $_->{type} => $_ } @{ ask($role => '/api/what_does_what')->{sections} } } } qw(editor admin);
    is_deeply([ sort keys %{ $sections{editor} } ], [qw(oppressor_superdoc superdoc)], 'what does what, for an editor');
    is_deeply([ sort keys %{ $sections{admin} } ], [qw(oppressor_superdoc restricted_superdoc setting superdoc)], '  and for an admin');
    ok((grep { lc $_->{title} eq 'create node' } @{ $sections{admin}{restricted_superdoc}{nodes} }), '  with the admin pages');

    for ([ '' => 0 ], [ '?offset=200' => 200 ], [ '?offset=x' => 0 ], [ '?offset=-1' => 0 ]) {
        is(ask(admin => "/api/ip_blacklist/list$_->[0]")->{offset}, $_->[1], "blocked addresses$_->[0] from $_->[1]");
    }

    my $draft = make('dp insured', 'draft', $target);
    $DB->sqlUpdate('draft', { publication_status => $DB->getNode('insured', 'publication_status')->{node_id} }, "draft_id=$draft");
    row(publish => publish_id => publish_id => $draft, publisher => $who{editor}{node_id});
    my $insured = sub { return scalar grep { $_->{node_id} == $draft } @{ ask($_[0] => '/api/your_insured_writeups')->{writeups} } };
    is_deeply([ $insured->('editor'), $insured->('admin') ], [ 1, 0 ], 'only the editor who insured it sees it');
};

done_testing;
