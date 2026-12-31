#!/usr/bin/perl -w

# The last pages that loaded their data on the server (see t/480 to t/483): the gift shop, the voting
# booth, the staff's listers and consoles, and the full-screen chat. Each is a pure gate now, and its API
# answers the people the page is for. Everything goes through the real app as real members; anything
# written belongs to throwaway ones.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use JSON;
use Test::More;
use Everything;
use Everything::API::blind_voting_booth;
use Everything::PureGates;
use Everything::SecurityLog qw(SECLOG_GIFTSHOP_TOPIC);
use TestRoute;
use TestSeed;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my %who = (guest => undef, map { $_->[0] => $DB->getNode($_->[1], 'user') }
    [ member => 'normaluser1' ], [ developer => 'genericdev' ], [ editor => 'genericeditor' ], [ admin => 'e2e_admin' ], [ root => 'root' ]);
my @ROLES = qw(guest member developer editor admin root);
my %AUDIENCE = (
    everyone    => \@ROLES,
    members     => [ grep { $_ ne 'guest' } @ROLES ],
    'edev up'   => [qw(developer editor admin root)],
    editors     => [qw(editor admin root)],
    admins      => [qw(admin root)],
    'root only' => ['root'],
);

my @at_end;
END { if ($DB) { $_->() for reverse @at_end; TestSeed::cleanup($DB) } }

sub person { my ($label, %opts) = @_; return $who{$label} = TestSeed::make_user($DB, $APP, label => $label, password => 'blah', %opts); }
sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }
sub set_vars {
    my ($person, %set) = @_;
    my $user = $DB->getNodeById($person->{node_id}, 'force');
    my $vars = Everything::Settings->of($user);
    @$vars{ keys %set } = values %set;
    Everything::Settings->save($user, $vars);
    $DB->updateNode($user, -1);
    return;
}
sub id_of { my ($title, @types) = @_; return $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title) . ' AND type_nodetype IN (' . join(',', map { $DB->getType($_)->{node_id} } @types) . ')'); }

# ---- The pages, and who they open for ---------------------------------------

# title => [what the page sends, who it opens for, its API, who that answers]
my $MESSAGES = 2044453;
my %PAGES = (
    'alphabetizer'          => [ 'alphabetizer', 'everyone', '/api/alphabetizer', 'everyone' ],
    'Blind Voting Booth'    => [ 'blind_voting_booth', 'members', '/api/blind_voting_booth', 'members' ],
    'Create Category'       => [ 'create_category', 'members', '/api/category/form', 'members' ],
    'E2 Gift Shop'          => [ 'e2_gift_shop', 'members', '/api/giftshop/status', 'members' ],
    'Everything2 Elsewhere' => [ 'everything2_elsewhere', 'everyone' ],
    'GNL'                   => [ 'gnl', 'admins', '/api/list_nodes/types', 'edev up' ],
    'ipfrom'                => [ 'ipfrom', 'everyone', '/api/ipfrom', 'everyone' ],
    'List Nodes of Type'    => [ 'list_nodes_of_type', 'everyone', '/api/list_nodes/types', 'edev up' ],
    'Server Telemetry'      => [ 'server_telemetry', 'editors', '/api/server_telemetry', 'editors' ],
    'SQL Prompt'            => [ 'sql_prompt', 'admins', '/api/sqlprompt', 'root only' ],
);
my @TYPES = qw(superdoc restricted_superdoc oppressor_superdoc fullpage);

subtest 'each page opens for who it always did, and sends nothing but its type' => sub {
    for my $title (sort keys %PAGES) {
        my ($type, $for) = @{ $PAGES{$title} };
        my $id = id_of($title, @TYPES);
        my @opened;
        for my $role (@ROLES) {
            my $data = ask($role => "/api/pagestate?node_id=$id")->{contentData} or next;
            next if ($data->{type} // '') ne $type;
            push @opened, $role;
            is_deeply($data, { type => $type }, $title) if @opened == 1;
        }
        is_deeply(\@opened, $AUDIENCE{$for}, "  for $for");
    }
};

subtest 'each API answers the people its page is for' => sub {
    for my $title (sort keys %PAGES) {
        my (undef, undef, $api, $for) = @{ $PAGES{$title} };
        next unless $api;
        my (@answered, @odd);
        for my $role (@ROLES) {
            my $r = ask($role => $api);
            push @odd, "$role: " . $route->status if $route->status != 200;
            if ($r->{success}) {
                push @answered, $role;
                my ($string) = encode_json($r) =~ /("(?:node_id|\w*_id|\w*_count|default_type|gp|level|votesLeft|formatStyle)":"-?[0-9]+")/;
                push @odd, "$role: $string" if $string;
            }
            elsif (grep { !/\A(?:error|success)\z/ } keys %$r) { push @odd, "$role: more than a message" }
        }
        is_deeply(\@answered, $AUDIENCE{$for}, "$api: $for");
        is_deeply(\@odd, [], '  with 200, numbers as numbers, and only a message to the rest');
    }
};

# ---- Full-screen chat -------------------------------------------------------

subtest 'full-screen chat' => sub {
    my ($plain, $bell) = map { person("dg-$_") } qw(plain bell);
    set_vars($plain, nodelets => '262');
    set_vars($bell, nodelets => '262,1930708');
    my %panels = (
        'chatterlight'         => [ [$MESSAGES], [ 1930708, $MESSAGES ] ],
        'chatterlight classic' => [ [$MESSAGES], [$MESSAGES] ],
        'Chatterlighter'       => [ [ 263, $MESSAGES ], [ 1930708, 263, $MESSAGES ] ],
    );
    for my $title (sort keys %panels) {
        my $id = id_of($title, 'fullpage');
        for my $who ([ 'dg-plain', 0 ], [ 'dg-bell', 1 ]) {
            my $state = ask($who->[0] => "/api/pagestate?node_id=$id");
            is_deeply($state->{contentData}{pagenodelets}, $panels{$title}[ $who->[1] ], "$title: panels for $who->[0]");
            ok($state->{contentData}{standalone}, '  without the site around it');
            is(ref $state->{messagesData}, 'ARRAY', '  with their messages');
            is(exists $state->{notificationsData} ? 1 : 0, $who->[1], '  and notifications for someone who has them');
        }
        ok(!ask(guest => "/api/pagestate?node_id=$id")->{messagesData}, "$title: a guest gets no messages");
    }
    is_deeply(Everything::PureGates::registry()->{chatterlight}{pagenodelets}, [ 1930708, $MESSAGES ], 'one viewer leaves the list whole for the next');
};

# ---- What each API answers --------------------------------------------------

subtest 'alphabetizer' => sub {
    my $me = person('dg-alpha');
    is_deeply(ask('dg-alpha' => '/api/alphabetizer'), { success => 1, separator => '0', sort_order => 0, ignore_case => 1, format_links => 0 }, 'the usual options');
    set_vars($me, alphabetizer_sep => 2, alphabetizer_sortorder => 1, alphabetizer_case => 1, alphabetizer_format => 1);
    is_deeply(ask('dg-alpha' => '/api/alphabetizer'), { success => 1, separator => '2', sort_order => 1, ignore_case => 0, format_links => 1 }, 'or their own');
};

subtest 'voting booth' => sub {
    my $me = person('dg-voter', votesleft => 0);
    is_deeply(ask('dg-voter' => '/api/blind_voting_booth'), { success => 1, state => 'no_votes_left' }, 'nobody votes without votes');

    my $voter = person('dg-voter2', votesleft => 7);
    my $id = $DB->sqlSelect('writeup_id', "writeup JOIN node ON node_id = writeup_id JOIN node e ON e.node_id = parent_e2node",
        "node.author_user = $who{member}{node_id} AND wrtype_writeuptype != " . $DB->getNode('definition', 'writeuptype')->{node_id}, 'ORDER BY writeup_id LIMIT 1');
    no warnings 'redefine';
    local *Everything::API::blind_voting_booth::_between = sub { return $id };
    my $r = ask('dg-voter2' => '/api/blind_voting_booth');
    is($r->{writeup}{node_id}, $id, 'a writeup to vote on');
    is($r->{votesLeft}, 7, '  and how many votes they have');
    is_deeply([ sort keys %{ $r->{writeup} } ], [qw(doctext node_id title)], '  and not whose it is, nor how it is doing');
    is_deeply([ sort keys %$r ], [qw(parent success votesLeft writeup)], '  anywhere');

    $DB->sqlInsert('vote', { vote_id => $id, voter_user => $voter->{node_id}, weight => 1, -votetime => 'NOW()' });
    push @at_end, sub { $DB->sqlDelete('vote', "voter_user=$voter->{node_id}") };
    is_deeply(ask('dg-voter2' => '/api/blind_voting_booth'), { success => 1, state => 'no_writeups' }, 'never one they have voted on');

    is(Everything::API::blind_voting_booth->new->_random_unvoted($APP->get_blessed_node($who{member})), undef, 'nor their own');
};

subtest 'create category' => sub {
    is_deeply(ask('dg-voter' => '/api/category/form'), { success => 1, state => 'needs_level' }, 'below Level 2 there is no form');
    my $r = ask(editor => '/api/category/form');
    is($r->{guest_user_id}, int $Everything::CONF->guest_user, 'an editor gets one');
    my @groups = map { $_->{title} } @{ $r->{usergroups} };
    ok((grep { $_ eq 'Content Editors' } @groups), '  with the usergroups they are in');
    is_deeply(\@groups, [ sort { lc $a cmp lc $b } @groups ], '  by name');
    is_deeply([ grep { !$DB->getNode($_, 'usergroup') } @groups ], [], '  and only usergroups');

    my $banned = person('dg-banned');
    $DB->sqlInsert('nodelock', { nodelock_node => $banned->{node_id}, nodelock_user => $who{root}{node_id}, nodelock_reason => 'test' });
    push @at_end, sub { $DB->sqlDelete('nodelock', "nodelock_node=$banned->{node_id}") };
    is_deeply(ask('dg-banned' => '/api/category/form'), { success => 1, state => 'forbidden' }, 'someone forbidden is told so');
};

subtest 'gift shop' => sub {
    my $me = person('dg-shop', GP => 120, votesleft => 3);
    set_vars($me, tokens => 2, easter_eggs => 1);
    my $r = ask('dg-shop' => '/api/giftshop/status');
    is_deeply([ @$r{qw(gp votesLeft tokens easterEggs coolsLeft chingCooldownMinutes)} ], [ 120, 3, 2, 1, 0, 0 ], 'what they have');
    ok($r->{canBuyChing}, '  and that they may buy a C!');
    my ($sec, $min, $hour, $day, $month, $year) = localtime(time - 3600);
    set_vars($me, chingbought => sprintf('%04d-%02d-%02d %02d:%02d:%02d', $year + 1900, $month + 1, $day, $hour, $min, $sec));
    $r = ask('dg-shop' => '/api/giftshop/status');
    ok(!$r->{canBuyChing}, '  or not, an hour after the last');
    cmp_ok(abs($r->{chingCooldownMinutes} - 23 * 60), '<=', 2, '  and how long to wait');

    Everything::SecurityLog->record(SECLOG_GIFTSHOP_TOPIC, $me->{node_id}, "$me->{title} changed room topic to 'tea'");
    push @at_end, sub { $DB->sqlDelete('seclog', "seclog_user=$me->{node_id}") };
    is(ask(member => '/api/giftshop/status')->{lastTopicChange}{details}, "$me->{title} changed room topic to 'tea'", 'and the last topic anyone bought');
};

subtest 'list nodes of type' => sub {
    my %types = map { my $role = $_; $role => { map { $_->{title} => $_->{node_id} } @{ ask($role => '/api/list_nodes/types')->{node_types} } } } qw(developer editor admin);
    is_deeply([ grep { exists $types{admin}{$_} } qw(user e2node writeup draft) ], [], 'nobody is offered the types the list refuses');
    is_deeply([ sort grep { !exists $types{editor}{$_} } keys %{ $types{admin} } ], ['restricted_superdoc'], "editors aren't offered the admins'");
    is_deeply([ sort grep { !exists $types{developer}{$_} } keys %{ $types{editor} } ], [qw(debate debatecomment oppressor_document oppressor_superdoc)], "nor developers the editors'");
    my @refused = grep { !ask(developer => "/api/list_nodes/list?type_id=$types{developer}{$_}")->{success} } sort keys %{ $types{developer} };
    is_deeply(\@refused, [], 'and every type offered can be listed');

    my $vars = Everything::Settings->of($DB->getNodeById($who{developer}{node_id}, 'force'));
    my $had = $vars->{ListNodesOfType_Type};
    push @at_end, sub { set_vars($who{developer}, ListNodesOfType_Type => $had // '') };
    for my $case ([ 'the one they chose last', $types{developer}{nodelet}, $types{developer}{nodelet} ], [ 'none yet', '', 0 ],
        [ 'one they may not list', $types{admin}{restricted_superdoc}, 0 ], [ 'nonsense', 'x1', 0 ]) {
        set_vars($who{developer}, ListNodesOfType_Type => $case->[1]);
        is(ask(developer => '/api/list_nodes/types')->{default_type}, $case->[2], "it opens on $case->[0]");
    }
};

subtest 'server telemetry, and the rest' => sub {
    my $r = ask(editor => '/api/server_telemetry');
    is(join(' ', sort keys %$r), 'apache_count app_workers cron_status health_check memory_analysis success worker_count', 'every report');
    like($r->{cron_status}, qr/\ACron (?:subsystem|status)/, '  on cron');
    like($r->{memory_analysis}, qr/PID\s+RSS/, '  on memory');
    is(ask(root => '/api/sqlprompt')->{formatStyle}, int(Everything::Settings->of($DB->getNodeById($who{root}{node_id}))->{sqlprompt_wrap} || 0), 'the console opens with the format they chose');
    ok(ask(guest => '/api/ipfrom')->{ip}, 'a guest comes from somewhere');
};

done_testing;
