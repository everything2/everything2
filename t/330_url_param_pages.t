#!/usr/bin/perl -w

# Pages whose URL parameters React reads (#4789): what the page itself sends doesn't depend on them,
# and the API that answers instead allows the same people the page does. Reads go through the real
# app as real members; anything written belongs to throwaway members and nodes.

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
    [ member => 'normaluser1' ], [ developer => 'genericdev' ], [ editor => 'genericeditor' ], [ admin => 'root' ]);
my @ROLES = qw(guest member developer editor admin);
my $STAMP = "$$ " . time;

my @made;
END {
    if ($DB) {
        for my $id (grep { $_ } @made) {
            my $n = $DB->getNodeById($id, 'force');
            $DB->nukeNode($n, -1, 1, 1) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }

# ---- The pages -------------------------------------------------------------

my $PARAMS = join '&', map { "$_=1" } qw(
    onlybuffalo newtitle p m o heaven year borguser lastnode_id ipaddy heaventitle for_node wu_id sectype
    startat username for_usergroup clinic_user fstlevel sndlevel prefill the_oracle_subject userEdit varEdit
    view_weblog days opencoffin nextweblog olde2nodeid);
$PARAMS .= '&other_user=root&spy_user=Webster%201913&fromuser=root';

# title => [type, what the page sends besides its type]
my @PAGES = (
    [ 'Buffalo Generator'          => 'buffalo_generator' ],
    [ 'Buffalo Haiku Generator'    => 'buffalo_haiku_generator' ],
    [ 'Clientdev Home'             => 'clientdev_home', qw(can_create clients nwing) ],
    [ 'Create Node'                => 'create_node', qw(default_type nodetypes) ],
    [ 'Display Categories'         => 'display_categories' ],
    [ "Dr. Nate's Secret Lab"      => 'dr_nate_s_secret_lab' ],
    [ 'Drafts'                     => 'drafts', undef ],
    [ 'E2 Bouncer'                 => 'e2_bouncer', 'rooms' ],
    [ 'E2 Editor Beta'             => 'e2_editor_beta', undef ],
    [ 'E2 Rot13 Encoder'           => 'e2_rot13_encoder' ],
    [ 'Historical Iron Noder Stats' => 'historical_iron_noder_stats' ],
    [ 'ip2name'                    => 'ip2name' ],
    [ 'Message Inbox'              => 'message_inbox', undef ],
    [ 'Node Heaven Title Search'   => 'node_heaven_title_search' ],
    [ 'Node Parameter Editor'      => 'node_parameter_editor' ],
    [ 'Renunciation Chainsaw'      => 'renunciation_chainsaw' ],
    [ 'Security Monitor'           => 'security_monitor' ],
    [ 'Show User Vars'             => 'show_user_vars' ],
    [ 'Simple Usergroup Editor'    => 'simple_usergroup_editor' ],
    [ 'The Borg Clinic'            => 'the_borg_clinic' ],
    [ 'The Everything2 Voting/Experience System' => 'voting_experience_system' ],
    [ 'The Node Crypt'             => 'the_node_crypt' ],
    [ 'The Old Hooked Pole'        => 'the_old_hooked_pole' ],
    [ 'The Oracle'                 => 'the_oracle', 'classic_mode' ],
    [ 'Topic Archive'              => 'topic_archive' ],
    [ 'Usergroup Picks'            => 'usergroup_picks' ],
    [ 'Who Is Doing What'          => 'who_is_doing_what' ],
);

subtest 'the pages send the same thing whatever the address holds' => sub {
    my @types = map { $DB->getType($_) } qw(superdoc restricted_superdoc oppressor_superdoc superdocnolinks);
    my $in    = join ',', map { int($_->{node_id}) } grep { $_ } @types;
    for my $page (@PAGES) {
        my ($title, $type, @data) = @$page;
        my $id = $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title) . " AND type_nodetype IN ($in)");
        ok($id, "$title exists") or next;
        my ($plain, $asked);
        for (1 .. 3) {    # again if they differ: a test running alongside may have added a draft in between
            $plain = ask(admin => "/api/pagestate?node_id=$id")->{contentData} || {};
            $asked = ask(admin => "/api/pagestate?node_id=$id&$PARAMS")->{contentData} || {};
            last if eq_hash($asked, $plain);
        }
        is($plain->{type}, $type, "$title is a $type");
        is_deeply($asked, $plain, '  whatever the parameters');
        next if @data && !defined $data[0];
        is_deeply([ sort keys %$plain ], [ sort 'type', @data ], '  with nothing but ' . (@data ? "its @data" : 'the type'));
    }
};

# ---- Who may ask -----------------------------------------------------------

subtest 'each API allows who its page does' => sub {
    my %to = (
        everyone => [@ROLES],
        members  => [qw(member developer editor admin)],
        editors  => [qw(editor admin)],
        admins   => ['admin'],
        settings => [qw(developer admin)],
    );
    for (
        [ '/api/display_categories'                      => 'everyone' ],
        [ '/api/historical_iron_noder_stats'             => 'everyone' ],
        [ '/api/levels/get_levels'                       => 'everyone' ],
        [ '/api/simple_usergroup_editor'                 => 'everyone' ],   # says no_access, tested below
        [ '/api/topic_archive'                           => 'members' ],
        [ '/api/usergrouppicks'                          => 'members' ],
        [ '/api/user_drafts?other_user=normaluser2'      => 'members' ],
        [ '/api/show_user_vars'                          => 'settings' ],
        [ '/api/security_monitor'                        => 'editors' ],
        [ '/api/oracle/vars?user=normaluser2'            => 'editors' ],
        [ '/api/oracle/vars?user=normaluser2&classic=1'  => 'admins' ],
        [ '/api/oracle/var?user=normaluser2&var=nodelets' => 'admins' ],
        [ '/api/borgclinic?clinic_user=normaluser2'      => 'admins' ],
        [ '/api/ip2name?ipaddy=192.0.2.1'                => 'admins' ],
        [ '/api/node_heaven_title_search?heaventitle=x'  => 'admins' ],
        [ '/api/node_parameter?node_id=113'              => 'admins' ],
        [ '/api/the_node_crypt'                          => 'admins' ],
        [ '/api/who_is_doing_what'                       => 'admins' ],
    ) {
        my ($path, $audience) = @$_;
        my (@allowed, @odd);
        for my $role (@ROLES) {
            my $r = ask($role => $path);
            push @odd, "$role: " . $route->status if $route->status != 200;
            if   ($r->{success}) { push @allowed, $role }
            else { push @odd, "$role: no message" unless $r->{error} }
        }
        is_deeply(\@allowed, $to{$audience}, "$path is for $audience");
        is_deeply(\@odd, [], '  answering 200 with a message to the rest');
    }
};

# ---- What they answer ------------------------------------------------------

my $writer = TestSeed::make_user($DB, $APP, label => 'urlp', password => 'blah');
$who{writer} = $writer;

subtest 'display categories' => sub {
    my $type = $DB->getType('category');
    push @made, map { $DB->insertNode("urlp category $_ $STAMP", 'category', $DB->getNodeById($writer->{node_id}), {}, 1) } 1 .. 51;
    my $first = ask(guest => "/api/display_categories?m=$writer->{title}");
    is(scalar @{ $first->{categories} }, 50, 'fifty a page');
    ok($first->{hasMore}, 'and more to come');
    is($first->{categories}[0]{maintainer_name}, $writer->{title}, 'all by the maintainer asked for');
    my $second = ask(guest => "/api/display_categories?m=$writer->{title}&p=1");
    is(scalar @{ $second->{categories} }, 1, 'the rest are on the next');
    ok(!$second->{hasMore}, 'which is the last');
    my $none = ask(guest => '/api/display_categories?m=nobody%20by%20this%20name');
    is($none->{maintainerName}, '', 'an unknown maintainer is dropped');
    ok(scalar @{ $none->{categories} }, 'and everything listed');
    for my $odd ('p=-1', 'p=abc', 'p=0%20OR%201', "m=%27%20OR%201=1--%20", 'o=x;') {
        ok(ask(guest => "/api/display_categories?$odd")->{success}, "$odd is harmless");
    }
};

subtest 'iron noders' => sub {
    my $r = ask(guest => '/api/historical_iron_noder_stats?year=99999');
    is($r->{year}, 2013, 'an impossible year gives 2013');
    ok(scalar @{ $r->{available_years} }, 'with the years there are');
};

subtest 'levels' => sub {
    my $r = ask(guest => '/api/levels/get_levels?first_level=2&second_level=4');
    is_deeply([ map { $_->{level} } @{ $r->{levels} } ], [ 2, 3, 4 ], 'the levels asked for');
    is($r->{vote_gp_chance}, $APP->vote_gp_chance + 0, 'and the chance of GP for a vote');
};

subtest "a member's stored settings" => sub {
    my $r = ask(admin => '/api/show_user_vars?username=normaluser2');
    is($r->{inspect_user}{title}, 'normaluser2', 'an admin sees the member asked for');
    ok(scalar @{ $r->{user_data} }, '  their record too');
    ok(!(grep { $_->{key} eq 'passwd' } @{ $r->{user_data} }), '  but no password');
    is(ask(admin => '/api/show_user_vars?username=nobody%20by%20this')->{inspect_user}{title}, 'root', 'or themselves for an unknown name');
    $r = ask(developer => '/api/show_user_vars?username=normaluser2');
    is($r->{inspect_user}{title}, 'genericdev', 'a developer only ever sees themselves');
    is_deeply($r->{user_data}, [], '  without the record');
};

subtest 'the oracle' => sub {
    my $target = TestSeed::make_user($DB, $APP, label => 'urlpo');
    my $node   = $DB->getNodeById($target->{node_id}, 'force');
    my $vars   = $APP->getVars($node);
    @$vars{qw(easter_eggs ipaddy noteletRaw userstyle)} = (7, '192.0.2.9', 'private note', $who{admin}{node_id});
    Everything::setVars($node, $vars);
    $DB->updateNode($node, -1);

    my $seen = sub {
        my ($role, $extra) = @_;
        return { map { $_->{key} => $_ } @{ ask($role => "/api/oracle/vars?user=$target->{title}" . ($extra || ''))->{vars} || [] } };
    };
    my $admin = $seen->('admin');
    is($admin->{easter_eggs}{value}, 7, 'an admin sees a var');
    is($admin->{ipaddy}{value}, '192.0.2.9', '  and the address');
    is($admin->{userstyle}{resolved_title}, 'root', '  and the node an id stands for');
    ok(!$admin->{noteletRaw}, '  never the notelet');
    my $editor = $seen->('editor');
    is($editor->{easter_eggs}{value}, 7, 'an editor sees the short list');
    is_deeply([ grep { !/\A(?:easter_eggs|nodelets|userstyle|wuhead|browser)\z/ } keys %$editor ], [], '  and nothing past it');
    my $classic = $seen->('admin', '&classic=1');
    ok($classic->{userstyle} && !$classic->{userstyle}{resolved_title}, 'the Classic is raw');
    is(ask(admin => "/api/oracle/var?user=$target->{title}&var=easter_eggs")->{value}, 7, 'one var, for the edit form');
    like(ask(admin => '/api/oracle/vars?user=nobody%20by%20this')->{error}, qr/User not found/, 'an unknown member is an error');
};

subtest 'drafts of another member' => sub {
    my %status = map { $_ => $DB->getNode($_, 'publication_status')->{node_id} } qw(private findable);
    my $owner  = $DB->getNodeById($writer->{node_id});
    for my $n (1 .. 22) {
        my $id = $DB->insertNode("urlp findable $n $STAMP", 'draft', $owner, { doctext => "text $n", publication_status => $status{findable} }, 1);
        push @made, $id;
    }
    push @made, $DB->insertNode("urlp private $STAMP", 'draft', $owner, { doctext => 'secret text', publication_status => $status{private} }, 1);

    my $path = "/api/user_drafts?other_user=$writer->{title}";
    for my $role (qw(member editor admin)) {
        my $r = ask($role => $path);
        is($r->{user}{node_id}, $writer->{node_id}, "$role: whose they are");
        is(scalar @{ $r->{drafts} }, 20, '  twenty at a time');
        is($r->{pagination}{total}, 22, '  of the findable ones');
        ok(!(grep { $_->{title} =~ /private/ } @{ $r->{drafts} }), '  never a private one');
    }
    my $rest = ask(member => "$path&offset=20");
    is(scalar @{ $rest->{drafts} }, 2, 'the rest follow');
    ok(!$rest->{pagination}{has_more} && !(grep { $_->{title} =~ /private/ } @{ $rest->{drafts} }), '  and that is all');
    for my $name ($writer->{title}, 'nobody by this name') {
        my $r = ask(writer => '/api/user_drafts?other_user=' . $name =~ s/ /%20/gr);
        ok($r->{success} && !$r->{user} && !@{ $r->{drafts} }, 'your own name or an unknown one lists nobody\'s');
    }
};

subtest 'renunciation: filling the form in for a writeup' => sub {
    my $row = $DB->sqlSelectHashref('writeup_id, author_user, parent_e2node', 'writeup JOIN node ON node_id=writeup_id',
        'parent_e2node > 0 AND author_user > 0', 'LIMIT 1');
    plan skip_all => 'no writeup' unless $row;
    my $r = ask(editor => "/api/renunciation?wu_id=$row->{writeup_id}");
    is($r->{user}, $DB->getNodeById($row->{author_user})->{title}, 'its author');
    is($r->{node}, $DB->getNodeById($row->{parent_e2node})->{title}, 'and e2node');
    ok(!ask(editor => "/api/renunciation?wu_id=$who{admin}{node_id}")->{success}, 'something else is refused');
    ok(!ask(member => "/api/renunciation?wu_id=$row->{writeup_id}")->{success}, 'and so is a member');
};

subtest 'usergroup picks: a staff list is for editors' => sub {
    my $gods = $DB->getNode('gods', 'usergroup')->{node_id};
    my $ce   = $DB->getNode('Content Editors', 'usergroup')->{node_id};
    for my $group ($gods, $ce) {
        my $r = ask(member => "/api/usergrouppicks?view_weblog=$group");
        ok(!$r->{success} && !$r->{entries}, 'a member can\'t open it');
        ok(!(grep { $_->{node_id} == $group } @{ $r->{groups} || [] }), '  nor see it listed');
        ok(ask(editor => "/api/usergrouppicks?view_weblog=$group")->{success}, '  an editor can');
    }
};

subtest 'clientdev weblog' => sub {
    ok(!ask($_ => '/api/clientdev_home')->{success}, "$_ is refused") for qw(guest member);
    my $r = ask(admin => '/api/clientdev_home?nextweblog=10');
    ok($r->{success} && $r->{has_newer} && $r->{next_newer} == 5 && $r->{next_older} == 15, 'an admin pages through it');
};

subtest 'topic archive' => sub {
    my $r = ask(member => '/api/topic_archive?startat=0');
    is(ref $r->{entries}, 'ARRAY', 'entries');
    ok(!$r->{hasPrev}, 'nothing before the first page');
    ok(ask(member => '/api/topic_archive?startat=1%20OR%201')->{success}, 'a bad start is harmless');
};

subtest 'nodes made lately' => sub {
    is(ask(admin => '/api/who_is_doing_what')->{days}, 2, 'two days unless asked');
    is(ask(admin => '/api/who_is_doing_what?days=400')->{days}, 30, 'thirty at most');
    my $r = ask(admin => '/api/who_is_doing_what?days=1');
    ok((grep { $_->{title} =~ /\Aurlp category/ } @{ $r->{nodes} }), 'a new category is there');
    ok(!(grep { $_->{type} eq 'draft' } @{ $r->{nodes} }), 'drafts never are');
};

done_testing;
