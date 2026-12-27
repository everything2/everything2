#!/usr/bin/perl -w

# More pages that loaded their data on the server (see t/480 and t/481): lists and numbers nearly all
# of which anyone may read. Each is a pure gate now, and its API answers the people the page is for.
# Everything goes through the real app as real members; anything written belongs to throwaway ones.

use strict;
use warnings;
use utf8;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use JSON;
use Test::More;
use Everything;
use Everything::API::everything_i_ching;
use TestRoute;
use TestSeed;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my %who = (guest => undef, map { $_->[0] => $DB->getNode($_->[1], 'user') }
    [ member => 'normaluser1' ], [ chanop => 'genericchanop' ], [ developer => 'genericdev' ],
    [ editor => 'genericeditor' ], [ admin => 'root' ]);
my @ROLES = qw(guest member chanop developer editor admin);
my $STAMP = "$$ " . time;

my (@here, @made);
END {
    if ($DB) {
        $DB->sqlDelete('room', "member_user=$_->{node_id}") for @here;
        $DB->nukeNode($_, -1, 0, 1) for grep { $_ } map { $DB->getNodeById($_) } grep { $_ } @made;
        TestSeed::cleanup($DB);
    }
}

sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }
sub person { my ($label, %opts) = @_; return $who{$label} = TestSeed::make_user($DB, $APP, label => $label, password => 'blah', %opts); }
sub set_vars {
    my ($person, %set) = @_;
    my $user = $DB->getNodeById($person->{node_id}, 'force');
    my $vars = $APP->getVars($user);
    @$vars{ keys %set } = values %set;
    Everything::setVars($user, $vars);
    $DB->updateNode($user, -1);
    return;
}

# The answer when one of the nodes it depends on isn't there
sub ask_without {
    my ($hidden, @ask) = @_;
    my $getNode = \&Everything::NodeBase::getNode;
    no warnings 'redefine';
    local *Everything::NodeBase::getNode = sub { return if ($_[1] // '') eq $hidden; goto &$getNode; };
    return ask(@ask);
}

# ---- The pages, and who they open for ---------------------------------------

# title => [its type, its API]; all but one are for everyone
my %PAGES = (
    'Available Rooms'          => [ 'available_rooms',          '/api/chatroom/rooms' ],
    'bad spellings listing'    => [ 'bad_spellings_listing',    '/api/bad_spellings_listing' ],
    'Bounty Hunters Wanted'    => [ 'bounty_hunters_wanted',    '/api/bounties' ],
    'cache dump'               => [ 'cache_dump',               '/api/cache_dump' ],
    'Clientdev Home'           => [ 'clientdev_home',           '/api/clientdev_home/clients' ],
    'Database Lag-o-meter'     => [ 'database_lag_o_meter',     '/api/database_lag_o_meter' ],
    'E2 Sperm Counter'         => [ 'e2_sperm_counter',         '/api/e2_sperm_counter' ],
    'E2 staff'                 => [ 'e2_staff',                 '/api/e2_staff' ],
    'Everything Finger'        => [ 'everything_finger',        '/api/everything_finger' ],
    'Everything I Ching'       => [ 'everything_i_ching' ],     # its writeups aren't in the dev database
    "Everything's Most Wanted" => [ 'everything_s_most_wanted', '/api/bounties' ],
    'iron noder progress'      => [ 'iron_noder_progress',      '/api/historical_iron_noder_stats/current' ],
    'List HTML tags'           => [ 'list_html_tags',           '/api/list_html_tags' ],
    'Nodeshells'               => [ 'nodeshells',               '/api/nodeshells/recent' ],
    'Theme Nirvana'            => [ 'theme_nirvana',            '/api/customstyle/popular' ],
);
my %OPENS_FOR = (cache_dump => ['admin']);

my $types = join ',', map { $DB->getType($_)->{node_id} } qw(superdoc restricted_superdoc oppressor_superdoc);

subtest 'each page opens for who it always did, and sends nothing but its type' => sub {
    for my $title (sort keys %PAGES) {
        my $type = $PAGES{$title}[0];
        my $id = $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title) . " AND type_nodetype IN ($types)");
        my @opened;
        for my $role (@ROLES) {
            my $data = ask($role => "/api/pagestate?node_id=$id")->{contentData} or next;
            next if $data->{type} eq 'permission_denied';
            push @opened, $role;
            is_deeply($data, { type => $type }, "$title sends its type") if @opened == 1;
        }
        is_deeply(\@opened, $OPENS_FOR{$type} || \@ROLES, "  for the same people");
    }
};

subtest 'each API answers the people its page is for' => sub {
    for my $title (sort keys %PAGES) {
        my ($type, $api) = @{ $PAGES{$title} };
        next unless $api;
        my (@answered, @odd, $strings);
        for my $role (@ROLES) {
            my $r = ask($role => $api);
            push @odd, "$role: " . $route->status if $route->status != 200;
            if ($r->{success}) {
                push @answered, $role;
                my ($string) = encode_json($r) =~ /("(?:node_id|user_id|group_id|\w*_node_id|\w*count|\w*size|queries|slow_queries|\w+_sperm|year)":"-?[0-9]+")/;
                push @odd, "$role: $string" if $string;
            }
            elsif (join(' ', sort keys %$r) ne 'error success') { push @odd, "$role: more than a message" }
        }
        is_deeply(\@answered, $OPENS_FOR{$type} || \@ROLES, "$api");
        is_deeply(\@odd, [], '  with 200, numbers as numbers, and only a message to the rest');
    }
};

# ---- What they answer -------------------------------------------------------

subtest 'rooms' => sub {
    my $rooms = ask(guest => '/api/chatroom/rooms')->{rooms};
    is(scalar @$rooms, $DB->sqlSelect('COUNT(*)', 'node', 'type_nodetype=' . $DB->getType('room')->{node_id}), 'all of them');
    is_deeply([ map { lc $_->{title} } @$rooms ], [ sort map { lc $_->{title} } @$rooms ], '  by title');
    is(ask_without('room', guest => '/api/chatroom/rooms')->{error}, 'Room nodetype not found', 'or why not');
};

subtest 'bad spellings' => sub {
    my $words = $APP->getVars($DB->getNode('bad spellings en-US', 'setting'));
    my $r     = ask(guest => '/api/bad_spellings_listing');
    my @words = grep { !/\A_/ && $_ ne 'nwing' } sort keys %$words;
    is_deeply([ map { $_->{invalid} } @{ $r->{spellings} } ], [ map { tr/_/ /r } @words ], 'every misspelling, and nothing that is only a setting');
    is_deeply([ @$r{qw(shown_count total_count)} ], [ scalar @words, scalar keys %$words ], '  counted');
    ok(!$r->{user_has_disabled}, '  with the hint on');

    set_vars(person('dtspell'), nohintSpelling => 1);
    ok(ask(dtspell => '/api/bad_spellings_listing')->{user_has_disabled}, 'or off');
    is(ask_without('bad spellings en-US', guest => '/api/bad_spellings_listing')->{error}, 'Error: unable to get spelling setting.', 'without the setting it says so');
};

subtest 'database lag' => sub {
    my $r = ask(guest => '/api/database_lag_o_meter');
    like($r->{uptime}, qr/\A\d+\+\d\d:\d\d:\d\d\z/, 'the uptime, in days and hours');
    my (undef, $slow) = $DB->{dbh}->selectrow_array(q{SHOW GLOBAL STATUS LIKE 'Slow_queries'});
    cmp_ok($r->{slow_queries}, '<=', $slow, "everyone's slow queries, not this connection's");
    cmp_ok($r->{slow_queries}, '>=', $slow - 50, '  (or thereabouts)');
    cmp_ok($r->{queries}, '>', 0, '  out of how many');
};

subtest 'staff' => sub {
    my $r = ask(guest => '/api/e2_staff');
    my $users = sub {
        my $group = $DB->getNode($_[0], 'usergroup') or return [];
        return [ map { $_->{title} } grep { $_->{type}{title} eq 'user' } map { $DB->getNodeById($_) } @{ $group->{group} } ];
    };
    my %in = (editors => 'Content Editors', gods => 'e2gods', sigtitle => 'sigtitle', chanops => 'chanops');
    is_deeply([ map { $_->{title} } @{ $r->{$_} } ], $users->($in{$_}), "$_: the members of $in{$_}") for sort keys %in;
    my %active = map { $_ => 1 } @{ $users->('e2gods') };
    is_deeply([ map { $_->{title} } @{ $r->{inactive} } ], [ grep { !$active{$_} } @{ $users->('gods') } ], 'inactive: the gods who are not in e2gods');
};

subtest "who's online" => sub {
    my $room = $DB->sqlSelect('node_id', 'node', 'type_nodetype=' . $DB->getType('room')->{node_id}, 'LIMIT 1');
    my @came = ([ dtopen => 0, 40, $room ], [ dthidden => 1, 2, 0 ]);
    for (@came) {
        my ($label, $hidden, $days, $in) = @$_;
        push @here, my $user = person($label);
        $DB->sqlInsert('room', { member_user => $user->{node_id}, nick => $user->{title}, room_id => $in, visible => $hidden,
            experience => 0, unixcreatetime => time - $days * 86400 });
    }
    my $seen = sub {
        my ($role) = @_;
        my %name = map { $who{$_}{node_id} => $_ } qw(dtopen dthidden);
        return { map { $name{ $_->{user_id} } => $_ } grep { $name{ $_->{user_id} } } @{ ask($role => '/api/everything_finger')->{users} } };
    };
    for my $role (@ROLES) {
        my $sees = $role =~ /chanop|editor|admin/ ? 'dthidden dtopen' : 'dtopen';
        is(join(' ', sort keys %{ $seen->($role) }), $sees, "$role sees $sees");
    }
    is_deeply($seen->('guest')->{dtopen}{room}, { node_id => 0 + $room, title => $DB->getNodeById($room)->{title} }, 'and where they are');
    is_deeply($seen->('chanop')->{dthidden}{flags}, [ { type => 'invisible' } ], 'hidden is marked');
    is_deeply($seen->('editor')->{dthidden}{flags}, [ { type => 'invisible' }, { type => 'newbie', days => 3 } ], '  and an editor sees how new they are');
    is_deeply($seen->('editor')->{dtopen}{flags}, [], '  but not after a month');
};

subtest 'i ching' => sub {
    is_deeply(ask(guest => '/api/everything_i_ching'), { success => 0, error => 'The I-Ching hexagram writeups are not available in this database. This page requires the 64 hexagram writeup nodes to function.' },
        'without its writeups it says so') if !$DB->getNode('Lin, approach', 'e2node');

    my %figures = %Everything::API::everything_i_ching::FIGURES;
    is(scalar(grep { /\A[BF]{6}\z/ } keys %figures), 64, 'there are sixty-four figures');
    is(scalar(keys %{ { reverse %figures } }), 64, '  each with its own name');

    # The one name that isn't plain ASCII finds its e2node
    push @made, $DB->insertNode($figures{BBBFFB}, 'e2node', $who{admin}, {}, 1);
    $DB->getCache->flushCache;
    my $sheng = $DB->sqlSelect('node_id', 'node', "title=X'5368C3AA6E672C2070757368696E6720757077617264' AND type_nodetype=" . $DB->getType('e2node')->{node_id});
    ok($sheng, 'Shêng is spelled as on the site');
    is($DB->getNode($figures{BBBFFB}, 'e2node')->{node_id}, $sheng, '  and found by name');

    # As if all sixty-four were written up
    my $text = $DB->insertNode("dt sign $STAMP", 'writeup', $who{admin}, { doctext => "The [sign] $STAMP" }, 1);
    push @made, $text;
    my $getNode = \&Everything::NodeBase::getNode;
    my %asked;
    no warnings 'redefine';
    local *Everything::NodeBase::getNode = sub {
        goto &$getNode unless ($_[2] // '') eq 'e2node';
        $asked{ $_[1] } = 1;
        return { node_id => 5, title => $_[1], group => [$text] };
    };
    my @odd;
    for (1 .. 60) {
        my $r = ask(guest => '/api/everything_i_ching');
        my ($first, $second) = @$r{qw(primary secondary)};
        push @odd, $r unless $r->{success} && "$first->{pattern}$second->{pattern}" =~ /\A[BF]{12}\z/ && $first->{title} && $second->{title}
            && $first->{text} eq "The [sign] $STAMP" && $second->{text} eq $first->{text};
    }
    is_deeply(\@odd, [], 'sixty casts: two figures each time, both with a name and a text');
    cmp_ok(scalar keys %asked, '>', 20, '  and not the same ones');
};

subtest 'nodeshells made in the last week' => sub {
    my %aged = (yesterday => 1.2, today => 0, 'long ago' => 9);
    my %id;
    for my $when (sort keys %aged) {
        $id{$when} = $DB->insertNode("dt shell $when $STAMP", 'e2node', $who{admin});
        push @made, $id{$when};
        $DB->sqlUpdate('node', { -createtime => 'NOW() - INTERVAL ' . int($aged{$when} * 24) . ' HOUR' }, "node_id=$id{$when}");
    }
    my $shells = ask(guest => '/api/nodeshells/recent')->{nodeshells};
    my %listed = map { $_->{node_id} => $_ } @$shells;
    is_deeply([ grep { $listed{ $id{$_} } } sort keys %id ], ['yesterday'], 'since a week ago, up to yesterday');
    is($listed{ $id{yesterday} }{title}, "dt shell yesterday $STAMP", '  by name');
    cmp_ok(scalar @$shells, '<=', 50, '  and no more than fifty');
};

subtest 'popular stylesheets' => sub {
    my $default = $DB->getNode($Everything::CONF->default_style, 'stylesheet');
    push @made, my $other = $DB->insertNode("dt style $STAMP", 'stylesheet', $who{admin}, {}, 1);
    my $count = sub {
        my $styles = ask(guest => '/api/customstyle/popular')->{stylesheets};
        ok($styles->[0]{node_id} == $default->{node_id} && $styles->[0]{is_default} && !exists $styles->[0]{user_count}, 'the default comes first, uncounted');
        my ($row) = grep { $_->{node_id} == $other } @$styles;
        return $row ? $row->{user_count} : 0;
    };
    is($count->(), 0, 'one that nobody uses is not listed');
    person($_) for qw(dtstyle dtgone);
    $DB->sqlUpdate('user', { -lasttime => $_->[1] }, "user_id=$who{$_->[0]}{node_id}") for [ dtstyle => 'NOW()' ], [ dtgone => 'NOW() - INTERVAL 7 MONTH' ];
    set_vars($who{$_}, userstyle => $other) for qw(dtstyle dtgone);
    set_vars($who{dtstyle}, customstyle => 'body{}');
    is($count->(), 1, 'then the others by how many use them, less anyone gone six months');

    my $r = ask(dtstyle => '/api/customstyle/popular');
    is($r->{current_style}{node_id}, $other, 'and your own');
    ok($r->{has_custom_style}, '  with whether you have changed it');
    $r = ask(guest => '/api/customstyle/popular');
    ok(!$r->{current_style} && !$r->{has_custom_style}, 'a guest has neither');
};

subtest 'iron noders' => sub {
    my $year = (localtime)[5] + 1900;
    my $r    = ask(member => '/api/historical_iron_noder_stats/current');
    is(join(' ', sort keys %$r), 'is_participant max_daylogs participants stats success writeup_goal year', "this year's");
    is($r->{year}, $year, '  is this year');
    ok(!exists $r->{stats}{min_writeups_positive}, "  without the past years' extra figure");
    my $past = ask(member => "/api/historical_iron_noder_stats?year=$year");
    is_deeply($past->{participants}, $r->{participants}, '  and counts as the page of past years does') if $past->{group_title} eq 'ironnoders';
    is_deeply(ask_without('ironnoders', member => '/api/historical_iron_noder_stats/current'), { success => 0, year => $year, error => 'Unable to find a list of iron noders.' }, 'or says there is no list');
};

subtest 'html tags and clients' => sub {
    is_deeply(ask(guest => '/api/list_html_tags')->{approvedTags}, $APP->getVars($DB->getNode('approved html tags', 'setting')), 'the approved tags, as set');
    my $clients = ask(guest => '/api/clientdev_home/clients')->{clients};
    is(scalar @$clients, $DB->sqlSelect('COUNT(*)', 'node', 'type_nodetype=' . $DB->getType('e2client')->{node_id}), 'every client');
};

done_testing;
