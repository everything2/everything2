#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 318_write_apis_real_route.t
#
# Write APIs that were only tested with a mock request (#4953), here through
# app.psgi: the sign-in, the permission gate, the one-at-a-time lock and the save
# are all the real ones, and each result is read back from the database.
#
# XP recalculation, suspensions, e2node tools, reparenting, favorites,
# blocking, guest likes and the admins' grants.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestSeed;
use TestRoute;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/;
};

initEverything('development-docker');
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my ($root, $editor, $chanop) = map { $DB->getNode($_, 'user')->{node_id} } qw(root genericeditor genericchanop);
my $stamp = "Write APIs $$ " . time();

my $AGES_AGO = '2020-01-01 00:00:00';
my $user = sub { my ($label, %o) = @_; return TestSeed::make_user($DB, $APP, label => $label, password => 'blah', lasttime => $AGES_AGO, %o) };
my ($alice, $bob, $carol) = map { $user->($_)->{node_id} } qw(wa-a wa-b wa-c);

my (@nodes, @extra_users);
my $make = sub {
    my ($title, $type, $author, $data) = @_;
    my $id = $DB->insertNode("$stamp $title", $type, $DB->getNodeById($author), $data || {}, 1);
    push @nodes, $id;
    return $id;
};
my $field = sub { my ($what, $table, $where) = @_; return scalar $DB->sqlSelect($what, $table, $where) };
my $title_of = sub { my ($id) = @_; return $DB->getNodeById($id, 'force')->{title} };

END {
    if ($DB) {
        my $ids = join ',', grep { $_ } @nodes, @extra_users, TestSeed::created_ids();
        if ($ids) {
            $DB->sqlDelete('links',         "from_node IN ($ids) OR to_node IN ($ids)");
            $DB->sqlDelete('firmlink_note', "from_node IN ($ids)");
            $DB->sqlDelete('suspension',    "suspension_user IN ($ids)");
            $DB->sqlDelete('likedit',       "likedit_node IN ($ids)");
            $DB->sqlDelete('likeitlog',     "liked_node_id IN ($ids)");
            $DB->sqlDelete('nodenote',      "nodenote_nodeid IN ($ids)");
        }
        for my $id (reverse @nodes) {
            my $n = $id && $DB->getNodeById($id, 'force') or next;
            $DB->nukeNode($n, -1, 1, 1);
        }
        for my $id (@extra_users) {
            $DB->sqlDelete('node', "node_id=$id"); $DB->sqlDelete('user', "user_id=$id"); $DB->sqlDelete('setting', "setting_id=$id");
        }
        TestSeed::cleanup($DB);
    }
}

# --- XP recalculation: once, for good -----------------------------------------------
subtest 'recalculating XP' => sub {
    # Only accounts from before November 2008 may, which goes by node id
    my $old_id = 1_900_000 + $$ % 50_000;
    $old_id++ while $field->('COUNT(*)', 'node', "node_id=$old_id") || $field->('COUNT(*)', 'user', "user_id=$old_id");
    push @extra_users, $old_id;
    $DB->sqlInsert('node', { node_id => $old_id, title => "wa-old-$$", type_nodetype => $DB->getType('user')->{node_id}, author_user => $old_id, -createtime => 'NOW()' });
    $DB->sqlInsert('user', { user_id => $old_id, passwd => 'x', salt => 'y', experience => 900, GP => 5, lasttime => $AGES_AGO });
    $DB->sqlInsert('setting', { setting_id => $old_id, vars => '' });
    my $money = sub { return join ',', $DB->sqlSelect('experience, GP', 'user', "user_id=$old_id") };

    is($route->post(undef, '/api/xp/recalculate', { confirmed => 1 })->{success}, 0, 'not for guests');
    my $young = $route->post($alice, '/api/xp/recalculate', { confirmed => 1 });
    like($young->{error}, qr/not eligible/, 'not for newer accounts');
    my $unsure = $route->post($old_id, '/api/xp/recalculate', {});
    like($unsure->{error}, qr/permanent/, 'not without agreeing that it is permanent');
    is($money->(), '900,5', '... and nothing has changed');

    my $stats = $route->post($old_id, '/api/xp/stats', {});
    ok($stats->{canRecalculate}, 'an older account may');
    my $done = $route->post($old_id, '/api/xp/recalculate', { confirmed => 1 });
    is($done->{success}, 1, 'and does') or diag($done->{error});
    is($done->{newXP}, $stats->{recalculatedXP}, 'to the XP that was offered');
    is($done->{gpBonus}, $stats->{gpBonus}, '... and the GP');
    is($money->(), join(',', $stats->{recalculatedXP}, 5 + $stats->{gpBonus}), 'both are saved');

    my $again = $route->post($old_id, '/api/xp/recalculate', { confirmed => 1 });
    like($again->{error}, qr/already recalculated/, 'only once');
    is($money->(), join(',', $stats->{recalculatedXP}, 5 + $stats->{gpBonus}), '... so the bonus comes once');

    # Naming someone else works for admins only; for anyone else it means themselves
    my $sneaky = $route->post($carol, '/api/xp/recalculate', { confirmed => 1, username => "wa-old-$$" });
    is($sneaky->{success}, 0, "a member can't recalculate someone else");
    is($route->post($root, '/api/xp/recalculate', { confirmed => 1, username => "nobody-$$" })->{success}, 0, 'an admin needs a real name');
};

# --- suspensions --------------------------------------------------------------------
subtest 'suspending' => sub {
    my %type = map { $_ => $DB->getNode($_, 'sustype')->{node_id} } qw(chat writeup);
    my $name = $title_of->($bob);
    my $held = sub { my ($t) = @_; return $field->('COUNT(*)', 'suspension', "suspension_user=$bob AND suspension_sustype=$type{$t}") };
    my $do = sub { my ($as, $what, $id) = @_; return $route->post($as, "/api/suspension/$what", { username => $name, sustype_id => $id }) };

    for my $as (undef, $alice) {
        my $r = $do->($as, 'suspend', $type{chat});
        ok(!$r->{success}, ($as ? 'a member' : 'a guest') . " can't");
    }
    is($do->($chanop, 'suspend', $type{chat})->{success}, 1, 'a chanop can, from chat');
    is($held->('chat'), 1, '... which is saved');
    is($field->('suspendedby_user', 'suspension', "suspension_user=$bob"), $chanop, '... with who did it');
    like($do->($chanop, 'suspend', $type{chat})->{message}, qr/already suspended/, 'but not twice');
    ok(!$do->($chanop, 'suspend', $type{writeup})->{success}, "nor from writing, which is the editors' call");
    is($held->('writeup'), 0, '... so nothing is saved');
    is($do->($editor, 'suspend', $type{writeup})->{success}, 1, 'an editor can');
    ok(!$do->($chanop, 'unsuspend', $type{writeup})->{success}, "a chanop can't undo that either");

    ok(!$do->($editor, 'suspend', $root)->{success}, "a node that isn't a kind of suspension is refused");
    is($field->('COUNT(*)', 'suspension', "suspension_user=$bob"), 2, '... and not saved');
    ok(!$do->($editor, 'suspend', 'chat')->{success}, 'so is a word');

    my %shown = map { $_->{type} => $_->{suspended} } @{ $route->get($editor, "/api/suspension/user/$name")->{suspensions} || [] };
    is_deeply([ @shown{qw(chat writeup)} ], [ 1, 1 ], 'an editor sees both');

    is($do->($chanop, 'unsuspend', $type{chat})->{success}, 1, 'a chanop lifts the chat one');
    is($held->('chat'), 0, '... which is gone');
    is($held->('writeup'), 1, '... and the other is not');
    ok(!$do->($chanop, 'unsuspend', $type{chat})->{success}, 'lifting it again says it was not there');
};

# --- e2node tools --------------------------------------------------------------------
subtest 'e2node tools' => sub {
    my ($from, $to) = map { $make->($_, 'e2node', $root) } 'tools from', 'tools to';
    my $firmlinks = sub { return $field->('COUNT(*)', 'links', "from_node=$from AND to_node=$to AND linktype=" . $DB->getNode('firmlink', 'linktype')->{node_id}) };

    for my $case ([ 'firmlink', { to_node => "$stamp tools to" } ], [ 'repair', {} ], [ 'orderlock', {} ], [ 'title', { new_title => "$stamp hijacked" } ]) {
        my ($tool, $body) = @$case;
        is($route->post($_, "/api/e2node/$from/$tool", $body)->{success}, 0, "$tool: not for " . ($_ ? 'members' : 'guests')) for undef, $alice;
    }
    is($title_of->($from), "$stamp tools from", 'nothing changed');
    is($firmlinks->(), 0, '... or was linked');

    my $linked = $route->post($editor, "/api/e2node/$from/firmlink", { to_node => "$stamp tools to", note_text => 'see also' });
    is($linked->{success}, 1, 'an editor firmlinks');
    is($firmlinks->(), 1, '... which is saved');
    is($field->('firmlink_note_text', 'firmlink_note', "from_node=$from AND to_node=$to"), 'see also', '... with its note');
    is_deeply([ map { [ @$_{qw(node_id title note_text)} ] } @{ $APP->node_by_id($from)->json_display($APP->node_by_id($editor))->{firmlinks} || [] } ],
        [ [ $to, "$stamp tools to", 'see also' ] ], '... and the page has both');
    my $second = $make->('tools again', 'e2node', $root);
    is($route->post($editor, "/api/e2node/$from/firmlink", { to_node => "$stamp tools again" })->{success}, 1, 'a second one, without a note');
    for my $reader (undef, $alice) {
        my $header = $route->get($reader, "/api/pagestate?node_id=$from")->{pageheader};
        is_deeply([ map { [ @$_{qw(title note)} ] } @{ $header->{firmlinks} || [] } ],
            [ [ "$stamp tools again", '' ], [ "$stamp tools to", 'see also' ] ], ($reader ? 'members' : 'guests') . ' see both under "See also", by title, with the note');
    }
    like($route->post($editor, "/api/e2node/$from/firmlink", { to_node => "$stamp tools to" })->{error}, qr/already exists/, 'once');
    like($route->post($editor, "/api/e2node/$from/firmlink", { to_node => "$stamp tools from" })->{error}, qr/itself/, 'not to itself');

    my $note = sub { return $field->('firmlink_note_text', 'firmlink_note', "from_node=$from AND to_node=$_[0]") };
    my $edit = sub { my ($as, $of, $text) = @_; return $route->put($as, "/api/e2node/$from/firmlink/$of", { note_text => $text }) };
    is($edit->($_, $to, 'mine')->{success}, 0, 'editing a note: not for ' . ($_ ? 'members' : 'guests')) for undef, $alice;
    is($note->($to), 'see also', '... so it stays');
    my $edited = $edit->($editor, $to, "  for the caf\x{e9} \x{2014} it's better  ");
    is($edited->{success}, 1, 'an editor changes a note') or diag(explain($edited));
    is_deeply({ map { $_->{node_id} => $_->{note_text} } @{ $edited->{firmlinks} } }, { $to => "for the caf\x{e9} \x{2014} it's better", $second => undef },
        '... and is sent the list with it, without the spaces around it');
    is($route->get(undef, "/api/pagestate?node_id=$from")->{pageheader}{firmlinks}[1]{note}, "for the caf\x{e9} \x{2014} it's better", '... which readers see');
    is($edit->($editor, $second, 'added later')->{success}, 1, 'a link without a note can be given one');
    is($note->($second), 'added later', '... which is saved');
    is($edit->($editor, $second, '0')->{success}, 1, 'even "0"');
    is($note->($second), '0', '... which is saved');
    like($edit->($editor, $to, 'x' x 1025)->{error}, qr/1024 characters/, 'a note that would be cut short is refused');
    is($route->put($editor, "/api/e2node/$from/firmlink/$to", {})->{success}, 0, '... and so is a request without one');
    like($note->($to), qr/better$/, '... and changes nothing');
    is($edit->($editor, $second, ' ')->{success}, 1, 'an empty note');
    is($field->('COUNT(*)', 'firmlink_note', "from_node=$from AND to_node=$second"), 0, '... removes it');
    is($firmlinks->(), 1, '... and no link goes');
    like($edit->($editor, $root, 'hello')->{error}, qr/does not exist/, "there's no note without a firm link");
    is($field->('COUNT(*)', 'firmlink_note', "from_node=$from AND to_node=$root"), 0, '... so none is saved');

    is($route->post($editor, "/api/e2node/$from/orderlock", {})->{success}, 1, 'an editor locks the order');
    is($field->('orderlock_user', 'e2node', "e2node_id=$from"), $editor, '... in their name');
    is($route->post($editor, "/api/e2node/$from/orderlock", { unlock => 1 })->{success}, 1, 'and unlocks it');
    is($field->('orderlock_user', 'e2node', "e2node_id=$from"), 0, '... which is saved');

    like($route->post($editor, "/api/e2node/$from/title", { new_title => "$stamp tools to" })->{error}, qr/already exists/, "a rename can't take a used title");
    is($route->post($editor, "/api/e2node/$from/title", { new_title => "$stamp renamed" })->{success}, 1, 'an editor renames');
    is($title_of->($from), "$stamp renamed", '... which is saved');
    is($route->post($editor, "/api/e2node/$root/title", { new_title => "$stamp user" })->{success}, 0, 'only e2nodes');
    is($title_of->($root), 'root', '... so a member keeps their name');
};

# --- reparenting -----------------------------------------------------------------------
subtest 'moving a writeup' => sub {
    my ($from, $to) = map { $make->($_, 'e2node', $root) } 'move from', 'move to';
    my $thing = $DB->getNode('thing', 'writeuptype')->{node_id};
    my $wu = $make->('move from (thing)', 'writeup', $alice, { parent_e2node => $from, doctext => 'x', wrtype_writeuptype => $thing });
    $DB->insertIntoNodegroup($DB->getNodeById($from, 'force'), -1, $wu);
    my $home = sub { return $field->('nodegroup_id', 'nodegroup', "node_id=$wu") };

    is($route->post($_, '/api/writeup_reparent/reparent', { new_e2node_id => $to, writeup_ids => [$wu] })->{success}, 0, 'not for ' . ($_ ? 'the author' : 'guests')) for undef, $alice;
    is($home->(), $from, '... so it stays');

    my $r = $route->post($editor, '/api/writeup_reparent/reparent', { new_e2node_id => $to, writeup_ids => [ $wu, $root ] });
    is($r->{moved_count}, 1, 'an editor moves the writeup, and only that') or diag(explain($r));
    is($home->(), $to, 'it is in the other e2node');
    is($field->('parent_e2node', 'writeup', "writeup_id=$wu"), $to, '... and knows it');
    is($title_of->($wu), "$stamp move to (thing)", '... by its title too');
};

# --- a member's own lists --------------------------------------------------------------
subtest 'favorites and blocking' => sub {
    my $favorite = $DB->getNode('favorite', 'linktype')->{node_id};
    my $links = sub { return $field->('COUNT(*)', 'links', "from_node=$alice AND to_node=$bob AND linktype=$favorite") };
    is($route->post(undef, "/api/favorites/$bob/action/favorite")->{success}, 0, 'guests have no favorites');
    is($route->post($alice, "/api/favorites/$bob/action/favorite")->{is_favorited}, 1, 'a member favorites another') for 1, 2;
    is($links->(), 1, 'which is saved once');
    is($route->post($alice, "/api/favorites/$alice/action/favorite")->{success}, 0, 'not themselves');
    is_deeply([ map { $_->{node_id} } @{ $route->get($alice, '/api/favorites/')->{favorites} || [] } ], [$bob], 'it is on their list');
    is($route->post($alice, "/api/favorites/$bob/action/unfavorite")->{success}, 1, 'and off again');
    is($links->(), 0, '... for good');

    my $ignores = sub { return $field->('COUNT(*)', 'messageignore', "messageignore_id=$alice AND ignore_node=$bob") };
    my $hidden = sub { my $v = Everything::Settings->of($DB->getNodeById($alice, 'force')); return $v->{unfavoriteusers} // '' };
    is($route->post($alice, '/api/userinteractions/create', { username => $title_of->($bob), hide_writeups => 1, block_messages => 1 })->{success}, 1, 'a member blocks another');
    is($ignores->(), 1, 'their messages');
    is($hidden->(), $bob, '... and writeups');
    is($route->post($alice, "/api/userinteractions/$bob/action/update", { hide_writeups => 1 })->{success}, 1, 'then only the writeups');
    is($ignores->(), 0, '... so messages come through');
    is($hidden->(), $bob, '... and writeups stay hidden');
    is($route->delete($alice, "/api/userinteractions/$bob/action/delete")->{success}, 1, 'then nothing');
    is($hidden->(), '', '... which is saved');
};

# --- guests' "I like it" ---------------------------------------------------------------
subtest 'a guest likes a writeup' => sub {
    # Only an author who has been here in the last month is told
    my $author = $user->('wa-d', lasttime => $DB->sqlSelect('NOW()'))->{node_id};
    my $wu = $make->('liked (thing)', 'writeup', $author, { doctext => 'x', wrtype_writeuptype => $DB->getNode('thing', 'writeuptype')->{node_id} });
    my $likes = sub { return $field->('COUNT(*)', 'likedit', "likedit_node=$wu") };
    is($route->post($alice, "/api/ilikeit/writeup/$wu")->{success}, 0, 'members vote instead');
    my $r = $route->post(undef, "/api/ilikeit/writeup/$wu");
    is($r->{success}, 1, 'a guest can') or diag($r->{error});
    is($likes->(), 1, '... which is saved');
    is($route->post(undef, "/api/ilikeit/writeup/$wu")->{already_liked}, 1, 'once');
    is($likes->(), 1, '... only');
    is($field->('COUNT(*)', 'message', "for_user=$author AND msgtext LIKE '%likes your writeup%'"), 1, 'and the author is told');
};

# --- taking away what is not there -------------------------------------------------------
subtest 'nothing to remove' => sub {
    my ($node, $other) = map { $make->($_, 'e2node', $root) } 'softlinks', 'softlinked';
    $DB->sqlInsert('links', { from_node => $node, to_node => $other, linktype => 0, hits => 1 });
    my $drop = sub { return $route->post($editor, "/api/e2node/$node/softlinks", { delete_ids => [$other] }) };
    is($drop->()->{deleted_count}, 1, 'a softlink is removed');
    is($drop->()->{deleted_count}, 0, '... and not counted again');

    my $category = $make->('category', 'category', $alice);
    my $remove = sub { return $route->post($editor, '/api/category/remove_member', { node_id => $category, member_id => $other }) };
    is($route->post($editor, '/api/category/add_member', { category_id => $category, node_id => $other })->{success}, 1, 'an entry goes in a category');
    is($remove->()->{success}, 1, 'and out');
    is($remove->()->{success}, 0, '... once');
};

# --- the admins' grants ---------------------------------------------------------------
subtest 'grants' => sub {
    my $name = $title_of->($bob);
    my $has = sub { my ($what) = @_; return $field->($what, 'user', "user_id=$bob") // 0 };
    my ($gp, $xp) = ($has->('GP'), $has->('experience'));
    my $give = sub { my ($as, $what, @u) = @_; return $route->post($as, "/api/superbless/$what", { users => \@u }) };

    $give->($_, 'grant_gp', { username => $name, amount => 50 }) for undef, $alice, $chanop;
    is($has->('GP'), $gp, 'GP: nobody below an editor grants it');
    $give->($editor, 'grant_xp', { username => $name, amount => 50 });
    is($has->('experience'), $xp, 'XP: nobody below an admin does');

    my $r = $give->($editor, 'grant_gp', { username => $name, amount => 50 }, { username => "nobody-$$", amount => 5 }, { username => $name, amount => '5e3' });
    is_deeply([ map { $_->{success} } @{ $r->{results} } ], [ 1, 0, 0 ], 'each name is answered');
    is($has->('GP'), $gp + 50, 'and only the good one is granted');
    is($give->($root, 'grant_xp', { username => $name, amount => 25 })->{results}[0]{success}, 1, 'an admin grants XP');
    is($has->('experience'), $xp + 25, '... which is saved');
};

# --- none of this counts as the member being here (they never signed in themselves) ---
is($field->('lasttime', 'user', "user_id=$bob"), $AGES_AGO, "being suspended, blocked or granted things leaves a member's last visit alone");

done_testing();
