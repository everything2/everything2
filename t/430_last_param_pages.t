#!/usr/bin/perl -w

# The last pages that read their address, and the ones that sent nothing but their type (#4789 did
# the others): each is a pure gate now, whose API answers exactly the people the page opens for.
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

my @made;
END {
    if ($DB) {
        for my $id (@made) {
            my $node = $DB->getNodeById($id, 'force');
            $DB->nukeNode($node, -1, 1, 1) if $node;
        }
        $DB->sqlDelete('nodenote', "notetext LIKE 'lastp $STAMP%'");
        TestSeed::cleanup($DB);
    }
}

sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }
# With a password, so they can sign in
sub person { my ($label, %opts) = @_; return TestSeed::make_user($DB, $APP, label => $label, password => 'blah', %opts); }

# ---- No page reads its address ----------------------------------------------

subtest 'only feeds, and what a search lands on, read parameters' => sub {
    my %may = map { $_ => 1 } qw(rdf_search short_url_lookup user_information_xml
        duplicates_found findings nothing_found);
    my @readers;
    for my $file (glob "$FindBin::Bin/../ecore/Everything/Page/*.pm") {
        open my $fh, '<', $file or die "$file: $!";
        my $code = do { local $/ = undef; <$fh> };
        close $fh;
        my ($page) = $file =~ m{([^/]+)\.pm\z};
        push @readers, $page if $code =~ /\b(?:int_)?param\(|->cgi\b|validate_username/ && $page !~ /_(?:ticker(?:_ii)?|atom_feed|search_interface)\z/;
    }
    is_deeply([ grep { !$may{$_} } @readers ], [], 'and no others');
};

# ---- The pages, and who they open for ---------------------------------------

my $PARAMS = join '&', map { "$_=1" } qw(yearsago startat author page start username m y days next filter_user
    filter_user_not ListNodesOfType_Sort token action user expiry repare old_e2node_id the_oracle_subject for_usergroup);

my %OPENS_FOR = (
    everyone => [@ROLES],
    members  => [qw(member chanop developer editor admin)],
    editors  => [qw(editor admin)],
    admins   => ['admin'],
);

# title => [who for, its type, its API (when there's one to ask for the page's data), other payload]
my %PAGES = (
    'A Year Ago Today'           => [ everyone => 'a_year_ago_today',   '/api/a_year_ago_today' ],
    'Confirm password'           => [ everyone => 'confirm_password',   '/api/users/confirm_link?user=root&action=reset' ],
    'Log Archive'                => [ everyone => 'log_archive',        '/api/log_archive' ],
    'Everything Poll Creator'    => [ members  => 'everything_poll_creator' ],
    'Golden Trinkets'            => [ members  => 'golden_trinkets',    '/api/user/karma' ],
    'Silver Trinkets'            => [ members  => 'silver_trinkets',    '/api/user/sanctity' ],
    'Site Trajectory'            => [ members  => 'site_trajectory',    '/api/trajectory/get_data' ],
    'Site Trajectory 2'          => [ members  => 'site_trajectory',    '/api/trajectory/get_data' ],
    'The Catwalk'                => [ members  => 'the_catwalk',        '/api/the_catwalk' ],
    'Your ignore list'           => [ members  => 'your_ignore_list',   '/api/messageignores/lists' ],
    'Your Nodeshells'            => [ members  => 'your_nodeshells',    '/api/nodeshells' ],
    'Altar of Sacrifice'         => [ editors  => 'altar_of_sacrifice', '/api/admin/writeups_by?author=root' ],
    'Fresh blood'                => [ editors  => 'fresh_blood',        '/api/new_users' ],
    'freshly bloodied'           => [ editors  => 'freshly_bloodied',   '/api/new_users?locked=1' ],
    'Manna from heaven'          => [ editors  => 'manna_from_heaven',  '/api/manna_from_heaven' ],
    'Magical Writeup Reparenter' => [ editors  => 'magical_writeup_reparenter', '/api/writeup_reparent?old_e2node_id=1' ],
    'The Oracle'                 => [ editors  => 'the_oracle',         '/api/oracle/vars?user=normaluser2', { classic_mode => 0 } ],
    'The Oracle Classic'         => [ admins   => 'the_oracle',         '/api/oracle/vars?user=normaluser2&classic=1', { classic_mode => 1 } ],
    'e2node reparenter'          => [ admins   => 'magical_writeup_reparenter' ],
    'Usergroup Press Gang'       => [ admins   => 'simple_usergroup_editor' ],
);

my %page_id = map {
    $_ => $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($_) . ' AND type_nodetype IN ('
        . join(',', map { $DB->getType($_)->{node_id} } qw(superdoc restricted_superdoc oppressor_superdoc)) . ')')
} keys %PAGES;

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
        is_deeply(ask(admin => "/api/pagestate?node_id=$page_id{$title}&$PARAMS")->{contentData}, { type => $type, %{ $also || {} } },
            '  whatever the address holds');
    }
};

subtest 'each API answers the same people' => sub {
    for my $title (sort keys %PAGES) {
        my ($audience, undef, $api) = @{ $PAGES{$title} };
        next unless $api;
        my (@answered, @odd);
        for my $role (@ROLES) {
            my $r = ask($role => $api);
            push @odd, "$role: " . $route->status if $route->status != 200;
            if   ($r->{success}) { push @answered, $role }
            else                 { push @odd, "$role: no message" unless $r->{error} }
        }
        is_deeply(\@answered, $OPENS_FOR{$audience}, "$api is for $audience");
        is_deeply(\@odd, [], '  answering 200 with a message to the rest');
    }
};

# ---- What they answer -------------------------------------------------------

subtest 'trinkets: your own, and for an admin anyone\'s' => sub {
    my $other = person('lptr');
    $DB->sqlUpdate('user', { karma => 12, sanctity => 34 }, "user_id=$other->{node_id}");
    $DB->getNodeById($other->{node_id}, 'force');
    $DB->{cache}->incrementGlobalVersion($DB->getNodeById($other->{node_id}));
    $who{other} = $other;

    my %has = (karma => 12, sanctity => 34);
    for my $kind (sort keys %has) {
        my $theirs = { success => 1, username => $other->{title}, node_id => $other->{node_id}, $kind => $has{$kind} };
        is_deeply(ask(other => "/api/user/$kind"), $theirs, "your own $kind");
        is_deeply(ask(admin => "/api/user/$kind?username=$other->{title}"), $theirs, '  an admin sees it by name');
        for my $role (qw(guest member editor)) {
            my $r = ask($role => "/api/user/$kind?username=$other->{title}");
            ok(!$r->{success} && !exists $r->{$kind}, "  a $role doesn't");
        }
        my $r = ask(admin => "/api/user/$kind?username=nobody%20by%20this%20name");
        is_deeply([ @$r{qw(success state error)} ], [ 0, 'no_such_user', "User 'nobody by this name' not found" ], '  nobody by that name');
    }
    is(ask(admin => '/api/user/karma?username=Webster_1913')->{username}, 'Webster 1913', 'underscores stand for spaces');
};

subtest 'nodeshells' => sub {
    my $maker = person('lpns');
    $who{maker} = $maker;
    my $shell = $DB->insertNode("lastp shell $STAMP", 'e2node', $DB->getNodeById($maker->{node_id}), {}, 1);
    push @made, $shell;
    $DB->sqlUpdate('e2node', { createdby_user => $maker->{node_id} }, "e2node_id=$shell");

    my $r = ask(maker => '/api/nodeshells');
    is_deeply([ map { $_->{title} } @{ $r->{nodeshells} } ], ["lastp shell $STAMP"], 'your own');
    is($r->{state}, undef, '  with nothing to say');
    $r = ask(member => "/api/nodeshells?username=$maker->{title}");
    is_deeply($r->{for_user}, { node_id => $maker->{node_id}, title => $maker->{title} }, 'any member may ask for another\'s');
    is(scalar @{ $r->{nodeshells} }, 1, '  and gets theirs');
    $r = ask(maker => '/api/nodeshells?username=nobody%20by%20this%20name');
    is($r->{state}, 'no_such_user', 'an unknown name says so');
    is($r->{for_user}{title}, $maker->{title}, '  with your own');
};

subtest 'ignore lists' => sub {
    my ($pest, $target) = (person('lpi1'), person('lpi2'));
    @who{qw(pest target)} = ($pest, $target);
    $APP->node_by_id($target->{node_id})->set_message_ignore($pest->{node_id}, 1);

    my $titles = sub { my ($r) = @_; return [ $r->{for_user}{title}, map { my $list = $_; join ',', map { $_->{title} } @{ $r->{$list} } } qw(ignoring_messages_from messages_ignored_by) ] };
    is_deeply($titles->(ask(target => '/api/messageignores/lists')), [ $target->{title}, $pest->{title}, '' ], 'who you ignore');
    is_deeply($titles->(ask(pest => '/api/messageignores/lists')), [ $pest->{title}, '', $target->{title} ], 'who ignores you');
    for my $role (qw(chanop admin)) {
        is_deeply($titles->(ask($role => "/api/messageignores/lists?username=$target->{title}")), [ $target->{title}, $pest->{title}, '' ], "a $role may ask about someone");
        is(ask($role => '/api/messageignores/lists?username=nobody%20by%20this%20name')->{state}, 'no_such_user', '  and hears of an unknown name');
    }
    for my $role (qw(member developer editor)) {
        my $r = ask($role => "/api/messageignores/lists?username=$target->{title}");
        is($r->{for_user}{title}, $who{$role}{title}, "a $role only ever sees their own");
        ok(!(grep { $_->{title} eq $pest->{title} } @{ $r->{ignoring_messages_from} }), '  not who the other ignores');
    }
};

subtest 'new users, and the locked ones' => sub {
    my $seen = $DB->sqlSelect('NOW()');
    my ($quiet, $active, $locked) = (person('lpn1'), person('lpn2', lasttime => $seen), person('lpn3', lasttime => $seen));
    $DB->sqlUpdate('user', { acctlock => $who{admin}{node_id}, nick => 'lpn3' }, "user_id=$locked->{node_id}");
    $DB->sqlInsert('nodenote', { nodenote_nodeid => $quiet->{node_id}, noter_user => $who{editor}{node_id}, notetext => "lastp $STAMP note" });

    # Every page, however many other tests' people there are
    my $all = sub {
        my ($path) = @_;
        my ($r, %found) = (undef);
        for (my $start = 0; !$r || @{ $r->{users} }; $start += 50) {
            $r = ask(editor => "$path&start=$start");
            $found{ $_->{user_id} } = $_ for @{ $r->{users} };
        }
        return \%found;
    };
    my $everyone = $all->('/api/new_users?x=1');
    is($everyone->{ $quiet->{node_id} }{lasttime}, undef, 'someone who never signed in');
    is($everyone->{ $quiet->{node_id} }{notetext}, "lastp $STAMP note", '  and the note about them');
    is($everyone->{ $active->{node_id} }{lasttime}, $seen, 'someone who did');
    ok($everyone->{ $locked->{node_id} }, 'and someone since locked');

    my $turned_away = $all->('/api/new_users?locked=1');
    is($turned_away->{ $locked->{node_id} }{locker_name}, 'root', 'locked: who by');
    ok(!$turned_away->{ $quiet->{node_id} } && !$turned_away->{ $active->{node_id} }, '  and nobody else');

    my $first = ask(editor => '/api/new_users?start=-5');
    ok($first->{start} == 0 && @{ $first->{users} } <= 50, 'a start below nothing is the first page');
    ok($first->{total_users} >= 3 && $first->{logged_in_count} >= 2 && $first->{locked_count} >= 1, 'the counts are of the week');
    ok($first->{total_users} >= $first->{logged_in_count}, '  signed in are among the signed up');
};

subtest "an author's writeups, for the Altar" => sub {
    my $author = person('lpaw');
    my $empty  = ask(editor => "/api/admin/writeups_by?author=$author->{title}");
    is_deeply($empty, { success => 1, author => { node_id => $author->{node_id}, title => $author->{title} },
        writeups => [], total => 0, page => 1, per_page => 100, total_pages => 0 }, 'none yet');

    push @made, map { $DB->insertNode(sprintf("lastp wu %03d $STAMP", $_), 'writeup', $DB->getNodeById($author->{node_id}), {%UNSEEN}, 1) } 1 .. 101;
    my $page = sub { return ask(editor => "/api/admin/writeups_by?author=$author->{title}&page=$_[0]") };
    my $first = $page->(1);
    is($first->{total_pages}, 2, 'a hundred to a page');
    is(scalar @{ $first->{writeups} }, 100, '  the first full');
    is_deeply([ map { $_->{title} } @{ $page->(2)->{writeups} } ], ["lastp wu 101 $STAMP"], '  the rest on the next, by title');
    is($page->($_)->{page}, 1, "page $_ is the first") for -3, 0, 'x';

    my $nobody = ask(editor => '/api/admin/writeups_by?author=nobody%20by%20this%20name');
    is($nobody->{error}, 'nobody by this name is not a user.', 'nobody by that name');
};

subtest 'manna from heaven' => sub {
    is(ask(editor => "/api/manna_from_heaven$_->[0]")->{numdays}, $_->[1], "days$_->[0]")
        for [ '', 30 ], [ '?days=7', 7 ], [ '?days=9999', 365 ], [ '?days=x', 30 ];
    my @names = map { $_->{username} } @{ ask(editor => '/api/manna_from_heaven')->{writeups} };
    ok((grep { $_ eq 'genericeditor' } @names) && (grep { $_ eq 'root' } @names), 'editors and gods');
    my %seen;
    is_deeply([ grep { $seen{$_}++ } @names ], [], '  each once');
    is_deeply(\@names, [ sort @names ], '  by name');
};

subtest 'log archive' => sub {
    my $month = sub { my $r = ask(guest => "/api/log_archive$_[0]"); return [ @$r{qw(month year)} ] };
    my ($this_month, $this_year) = (gmtime)[4, 5];
    my $now = [ $this_month + 1, $this_year + 1900 ];
    is_deeply($month->(''), $now, 'this month unless asked');
    is_deeply($month->('?m=2&y=2003'), [ 2, 2003 ], 'the one asked for');
    is_deeply($month->('?m=13&y=1996'), $now, 'or this one again for what there never was');

    my $owner = $DB->getNodeById(person('lplg')->{node_id});
    my %title = (day_logs => 'March 5, 1998', dream_logs => 'Dream Log: March 5, 1998', editor_logs => 'Editor Log: March 1998', root_logs => 'root log: March 1998');
    my $kind  = $DB->sqlSelect('node_id', 'node', "title='log' AND type_nodetype=" . $DB->getType('writeuptype')->{node_id}) || $DB->sqlSelect('writeuptype_id', 'writeuptype', '1=1', 'LIMIT 1');
    my %id;
    for my $log (keys %title) {
        my $parent = $DB->getNode($title{$log}, 'e2node');
        my $parent_id = $parent ? $parent->{node_id} : $DB->insertNode($title{$log}, 'e2node', $owner, {}, 1);
        push @made, $parent_id unless $parent;
        $id{$log} = $DB->insertNode("$title{$log} (log) $STAMP", 'writeup', $owner, {%UNSEEN}, 1);
        push @made, $id{$log};
        $DB->sqlUpdate('writeup', { parent_e2node => $parent_id, wrtype_writeuptype => $kind }, "writeup_id=$id{$log}");
    }
    my $march = ask(guest => '/api/log_archive?m=3&y=1998');
    for my $log (sort keys %title) {
        is_deeply([ map { $_->{parent_title} } grep { $_->{writeup_id} == $id{$log} } @{ $march->{$log} } ], [ $title{$log} ], "$log holds $title{$log}");
    }
    my $april = ask(guest => '/api/log_archive?m=4&y=1998');
    ok(!(grep { my $w = $_->{writeup_id}; grep { $_ == $w } values %id } map { @{ $april->{$_} } } keys %title), 'and April has none of them');
};

subtest 'the catwalk' => sub {
    my $tailor = person('lpcw');
    push @made, map { $DB->insertNode("lastp style $_ $STAMP", 'stylesheet', $DB->getNodeById($tailor->{node_id}), {}, 1) } qw(b a);
    my $titles = sub { my ($query) = @_; return [ map { $_->{title} =~ /\Alastp style (\w)/ } @{ ask(member => "/api/the_catwalk?$query")->{stylesheets} } ] };

    is_deeply($titles->("filter_user=$tailor->{title}"), [qw(a b)], 'one member\'s, by title');
    is_deeply($titles->("filter_user=$tailor->{title}&ListNodesOfType_Sort=nameD"), [qw(b a)], '  or the other way');
    is_deeply($titles->("filter_user=$tailor->{title}&ListNodesOfType_Sort=junk"), [qw(a b)], '  an unknown sort is by title');
    is_deeply($titles->("filter_user=$tailor->{title}&next=1"), ['b'], '  from the second on');
    is_deeply($titles->("filter_user=$tailor->{title}&filter_user_not=1"), [], 'everyone else\'s');
    my $r = ask(member => '/api/the_catwalk?filter_user=nobody%20by%20this%20name');
    ok($r->{filter}{user_name} eq '' && $r->{pagination}{total} >= 2, 'an unknown name filters nothing');
    ok(!$r->{has_custom_style}, 'no style of their own');

    $who{tailor} = $tailor;
    my $user = $DB->getNodeById($tailor->{node_id}, 'force');
    my $vars = Everything::Settings->of($user);
    @$vars{qw(customstyle userstyle ListNodesOfType_Sort)} = ('body { color: red }', $made[-1], 'nameD');
    Everything::Settings->save($user, $vars);
    $DB->updateNode($user, -1);
    $r = ask(tailor => '/api/the_catwalk');
    ok($r->{has_custom_style}, 'a custom style is noticed');
    is_deeply($r->{current_style}, { node_id => $made[-1], title => "lastp style a $STAMP" }, '  and the one they use');
    is($r->{current_sort}, 'nameD', '  and how they like lists sorted');
};

subtest 'an emailed link' => sub {
    my ($good, $locked) = (person('lpcl'), person('lpck'));
    $DB->sqlUpdate('user', { acctlock => $who{admin}{node_id} }, "user_id=$locked->{node_id}");
    $DB->{cache}->incrementGlobalVersion($DB->getNodeById($locked->{node_id}, 'force'));
    my $page    = sub { return '/node/' . $DB->getNode($_[0], 'superdoc')->{node_id} };
    my ($later, $before) = (time + 600, time - 600);
    my $nobody  = 'nobody by this name';

    for (
        [ 'a good activation link'  => 'activate', $good->{title},   $later,  { state => 'login_required' } ],
        [ 'a good reset link'       => 'reset',    $good->{title},   $later,  { state => 'login_required' } ],
        [ 'no expiry'               => 'reset',    $good->{title},   '',      { state => 'login_required' } ],
        [ 'some other action'       => 'dance',    $good->{title},   $later,  { state => 'invalid_action' } ],
        [ 'an old activation link'  => 'activate', $good->{title},   $before, { state => 'expired', renewLink => $page->('Sign up') } ],
        [ 'an old reset link'       => 'reset',    $good->{title},   $before, { state => 'expired', renewLink => $page->('Reset password') } ],
        [ 'an old link for nobody'  => 'reset',    $nobody,          $before, { state => 'expired', renewLink => $page->('Reset password') } ],
        [ 'a link for nobody'       => 'activate', $nobody,          $later,  { state => 'no_user', signupLink => $page->('Sign up') } ],
        [ 'activating a locked one' => 'activate', $locked->{title}, $later,  { state => 'login_required' } ],
        [ 'resetting a locked one'  => 'reset',    $locked->{title}, $later,  { state => 'login_required' } ],
        [ 'no name'                 => 'reset',    '',               $later,  { state => 'missing_params' } ],
        [ 'no action'               => '',         $good->{title},   $later,  { state => 'missing_params' } ],
    ) {
        my ($what, $action, $name, $expiry, $answer) = @$_;
        my $query = 'user=' . ($name =~ s/ /%20/gr) . "&action=$action&expiry=$expiry";
        is_deeply(ask(guest => "/api/users/confirm_link?$query"), { success => 1, %$answer }, "$what: $answer->{state}");
        # The form's own answer agrees, with a password and token that aren't right
        is($route->post(undef, '/api/users/confirm', { username => $name, passwd => 'x', token => 'x', action => $action, expiry => $expiry })->{state},
            $answer->{state}, '  as confirm says') unless $what eq 'no expiry';
    }
};

done_testing;
