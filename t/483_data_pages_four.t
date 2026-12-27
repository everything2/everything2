#!/usr/bin/perl -w

# A member's own pages (settings, messages, drafts and the like) and the help pages beside them, which
# loaded their data on the server (see t/480 to t/482). Each is a pure gate now, and its API answers the
# people the page is for with what is theirs. Everything goes through the real app as real members;
# anything written belongs to throwaway ones.

use strict;
use warnings;
use utf8;

use FindBin;
use lib "$FindBin::Bin/lib";
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use JSON;
use Digest::MD5 qw(md5_hex);
use Test::More;
use Everything;
use Everything::API::settings;
use TestRoute;
use TestSeed;

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';

my %who = (guest => undef, map { $_->[0] => $DB->getNode($_->[1], 'user') }
    [ member => 'normaluser1' ], [ developer => 'genericdev' ], [ editor => 'genericeditor' ], [ admin => 'root' ]);
my @ROLES = qw(guest member developer editor admin);

my @made;
END {
    if ($DB) {
        my $ids = join ',', map { int $_->{node_id} } @{ people() };
        if ($ids) {
            $DB->sqlDelete($_->[0], "$_->[1] IN ($ids)") for [ message => 'for_user' ], [ message_outbox => 'author_user' ],
                [ messageignore => 'messageignore_id' ], [ links => 'from_node' ], [ nodegroup => 'node_id' ];
        }
        $DB->nukeNode($_, -1, 0, 1) for grep { $_ } map { $DB->getNodeById($_) } @made;
        TestSeed::cleanup($DB);
    }
}

my %new;
sub people { return [ values %new ]; }
sub person { my ($label, %opts) = @_; return $new{$label} = $who{$label} = TestSeed::make_user($DB, $APP, label => $label, password => 'blah', %opts); }
sub ask { my ($role, $path) = @_; return $route->get($who{$role}, $path); }
sub set_vars {
    my ($person, %set) = @_;
    my $user = $DB->getNodeById($person->{node_id}, 'force');
    my $vars = $APP->getVars($user);
    @$vars{ keys %set } = values %set;
    Everything::setVars($user, $vars);
    $DB->updateNode($user, -1);
    return;
}
sub node_link {
    my ($person, $linktype, @to) = @_;
    $DB->sqlInsert('links', { from_node => $person->{node_id}, to_node => $_->{node_id}, linktype => $DB->getNode($linktype, 'linktype')->{node_id} }) for @to;
    return;
}
sub titles { return [ map { $_->{title} } @{ $_[0] } ]; }

# ---- The pages, and who they open for ---------------------------------------

# title => [what the page sends, its API]
my %PAGES = (
    'Admin Settings'         => [ { type => 'settings', defaultTab => 'admin' } ],
    'Advanced Settings'      => [ { type => 'settings', defaultTab => 'advanced' } ],
    'Chatterbox help topics' => [ { type => 'chatterbox_help_topics' }, '/api/chatterbox_help_topics' ],
    'Cool Archive'           => [ { type => 'cool_archive' }, '/api/cool_archive' ],
    'Drafts'                 => [ { type => 'drafts' }, '/api/drafts' ],
    'E2 Editor Beta'         => [ { type => 'e2_editor_beta' }, '/api/drafts' ],
    'EDev FAQ'               => [ { type => 'edev_faq' }, '/api/edev_faq' ],
    'macro FAQ'              => [ { type => 'macro_faq' }, '/api/preferences/macros' ],
    'Message Inbox'          => [ { type => 'message_inbox' }, '/api/messages/mailbox' ],
    'Message Outbox'         => [ { type => 'message_inbox', defaultTab => 'outbox' }, '/api/messages/mailbox?outbox=1' ],
    'My Achievements'        => [ { type => 'my_achievements' }, '/api/achievements' ],
    'Node backup'            => [ { type => 'node_backup' }, '/api/nodebackup' ],
    'Nodelet Settings'       => [ { type => 'settings', defaultTab => 'nodelets' } ],
    'Notelet Editor'         => [ { type => 'notelet_editor' }, '/api/notelet' ],
    'Old Writeup Settings'   => [ { type => 'settings', defaultTab => 'advanced' } ],
    'Page of Cool'           => [ { type => 'page_of_cool' }, '/api/page_of_cool/editors' ],
    'Settings'               => [ { type => 'settings' }, '/api/settings' ],
    'Sign up'                => [ { type => 'sign_up' } ],
    'Style Defacer'          => [ { type => 'style_defacer' }, '/api/customstyle' ],
    'Your Gravatar'          => [ { type => 'your_gravatar' }, '/api/your_gravatar' ],
);
my %PUBLIC = map { $_ => 1 } ('Chatterbox help topics', 'Cool Archive', 'EDev FAQ', 'macro FAQ', 'Notelet Editor', 'Page of Cool', 'Sign up');

my $types = join ',', map { $DB->getType($_)->{node_id} } qw(superdoc superdocnolinks);

subtest 'each page opens for who it always did, and sends nothing but its type and tab' => sub {
    for my $title (sort keys %PAGES) {
        my $id = $DB->sqlSelect('node_id', 'node', 'title=' . $DB->quote($title) . " AND type_nodetype IN ($types)");
        my @opened;
        for my $role (@ROLES) {
            my $data = ask($role => "/api/pagestate?node_id=$id")->{contentData} or next;
            next if ($data->{type} // '') ne $PAGES{$title}[0]{type};
            push @opened, $role;
            is_deeply($data, $PAGES{$title}[0], "$title") if @opened == 1;
        }
        is_deeply(\@opened, $PUBLIC{$title} ? \@ROLES : [ grep { $_ ne 'guest' } @ROLES ], '  for the same people');
    }
};

subtest 'each API answers the people its page is for' => sub {
    for my $title (sort keys %PAGES) {
        my $api = $PAGES{$title}[1] or next;
        my (@answered, @odd);
        for my $role (@ROLES) {
            my $r = ask($role => $api);
            if ($r->{success}) {
                push @answered, $role;
                push @odd, "$role: " . $route->status if $route->status != 200;
                my ($string) = encode_json($r) =~ /("(?:node_id|\w*_id|\w*count|total|enabled|block_messages|hide_writeups)":"-?[0-9]+")/;
                push @odd, "$role: $string" if $string && $api !~ /cool_archive|messages|achievements/;
            }
            elsif (grep { !/\A(?:error|success)\z/ } keys %$r) { push @odd, "$role: more than a message" }
        }
        is_deeply(\@answered, $PUBLIC{$title} ? \@ROLES : [ grep { $_ ne 'guest' } @ROLES ], $api);
        is_deeply(\@odd, [], '  with 200, numbers as numbers, and only a message to the rest');
    }
};

# ---- Settings ---------------------------------------------------------------

subtest 'settings: preferences' => sub {
    my $me = person('df-prefs');
    my $r  = ask('df-prefs' => '/api/settings');
    is_deeply([ grep { $r->{settingsPreferences}{$_} } keys %{ $r->{settingsPreferences} } ], [], 'someone new has nothing set');
    is($r->{advancedPreferences}{repThreshold}, '', "  and the site's own reputation threshold");
    is($r->{repThresholdDefault}, int $Everything::CONF->writeuplowrepthreshold, '  which is this');
    is_deeply([ @$r{qw(nodelets blockedUsers favoriteUsers bookmarks)} ], [ [], [], [], [] ], '  and no lists');
    is_deeply([ grep { exists $r->{$_} } qw(editorPreferences macros) ], [], "  and nothing of the editors'");
    is_deeply([ grep { $_->{enabled} } @{ $r->{notificationPreferences} } ], [], '  and no notifications');

    my $style = $r->{availableStylesheets}[1];
    my ($first, $second) = @{ $r->{notificationPreferences} };
    set_vars($me, votesafety => 1, fxDuration => '400', hidelastseen => 1, HideNewWriteups => 'off', repThreshold => 'none', userstyle => $style->{node_id},
        settings => encode_json({ notifications => { $second->{node_id} => 1, $first->{node_id} => 0 } }));
    $r = ask('df-prefs' => '/api/settings');
    is_deeply([ @{ $r->{settingsPreferences} }{qw(votesafety fxDuration coolsafety userstyle)} ], [ 1, 400, 0, $style->{node_id} ], 'then what they chose');
    is_deeply([ @{ $r->{advancedPreferences} }{qw(hidelastseen HideNewWriteups repThreshold)} ], [ 1, 0, 'none' ], '  with an old "off" as 0');
    is_deeply([ map { $_->{node_id} } grep { $_->{enabled} } @{ $r->{notificationPreferences} } ], [ $second->{node_id} ], '  and the notifications they want');

    set_vars($me, settings => 'not json');
    $r = ask('df-prefs' => '/api/settings');
    ok($r->{success}, "settings that can't be read are none");
    is(Everything::API::settings::_threshold(' '), '0', '  and a blank threshold is 0');
    is_deeply([ grep { $_->{description} =~ /[\[\]]/ } @{ $r->{notificationPreferences} } ], [], 'descriptions are plain text');
};

subtest 'settings: what they can choose from' => sub {
    my $member = ask(member => '/api/settings');
    my $editor = ask(editor => '/api/settings');
    is_deeply([ grep { my $t = $_; !grep { $_ eq $t } @{ titles($member->{availableNodelets}) } } @{ titles($editor->{availableNodelets}) } ],
        [ 'For Review', 'Master Control', 'Neglected Drafts' ], "the staff's nodelets are offered to staff only");
    my %themes = map { $_ => 1 } @{ titles($member->{availableStylesheets}) };
    ok($themes{ $Everything::CONF->default_style }, 'the default is among the themes');
    is_deeply([ grep { $themes{$_} } qw(basesheet print ResponsiveBase Responsive2) ], [], '  and the shared stylesheets are not');
    is($member->{defaultStylesheetId}, $DB->getNode($Everything::CONF->default_style, 'stylesheet')->{node_id}, '  and it says which is the default');
};

subtest 'settings: nodelets' => sub {
    my $me = person('df-lets');
    my ($new, $chat) = map { $DB->getNode($_, 'nodelet')->{node_id} } 'New Writeups', 'Chatterbox';
    set_vars($me, nodelets => " $chat,junk,$new,999999999", num_newwus => 30);
    my $r = ask('df-lets' => '/api/settings');
    is_deeply($r->{nodelets}, [ { node_id => 0 + $chat, title => 'Chatterbox' }, { node_id => 0 + $new, title => 'New Writeups' } ], 'in their order, less what is not a nodelet');
    is_deeply($r->{nodeletSettings}, { $new => { num_newwus => 30, nw_nojunk => 0 } }, '  with the settings of the one that has some');
};

subtest 'settings: other users, and bookmarks' => sub {
    my $me = person('df-list');
    my @others = map { person("df-o$_") } 1 .. 4;
    set_vars($me, unfavoriteusers => "$others[0]{node_id}, $others[1]{node_id}");
    $DB->sqlInsert('messageignore', { messageignore_id => $me->{node_id}, ignore_node => $_->{node_id} }) for @others[1, 2];
    my $tea = $DB->getNode('tomato', 'e2node');
    node_link($me, 'favorite', $others[3], $tea);
    push @made, my $draft = $DB->insertNode("df kept draft $$", 'draft', $DB->getNodeById($others[3]{node_id}), { doctext => 'text' });
    $DB->sqlUpdate('draft', { publication_status => $DB->getNode('private', 'publication_status')->{node_id} }, "draft_id=$draft");
    node_link($me, 'bookmark', $tea, $others[0], $DB->getNodeById($draft, 'force'));

    my $r = ask('df-list' => '/api/settings');
    is_deeply([ map { [ @$_{qw(node_id type hide_writeups block_messages)} ] } @{ $r->{blockedUsers} } ],
        [ map { [ 0 + $others[ $_->[0] ]{node_id}, 'user', @$_[1, 2] ] } [ 0, 1, 0 ], [ 1, 1, 1 ], [ 2, 0, 1 ] ], 'whose writeups are hidden, and whose messages are blocked');
    is_deeply($r->{favoriteUsers}, [ { node_id => 0 + $others[3]{node_id}, title => $others[3]{title} } ], 'favourites, users only');
    is_deeply([ sort @{ titles($r->{bookmarks}) } ], [ sort 'tomato', $others[0]{title} ], 'and the bookmarks they can still open');
};

subtest 'settings: the profile' => sub {
    my $me = person('df-prof', email => 'df-prof@example.com');
    set_vars($me, motto => 'Onward', mission => 'Tea');
    my $r = ask('df-prof' => '/api/settings')->{profileData};
    is_deeply([ @$r{qw(email motto mission specialties realname pending_email)} ], [ 'df-prof@example.com', 'Onward', 'Tea', '', '', '' ], 'their own');
    is(join(' ', sort keys %$r), 'doctext email employment imgsrc imgsrc_url mission motto pending_email realname specialties', '  and no more of the account than the form shows');
};

subtest "settings: an editor's macros" => sub {
    my $r = ask(editor => '/api/settings');
    is_deeply([ map { $_->{name} } @{ $r->{macros} } ], [qw(html misc1 misc2 newbie nv room wukill)], 'the seven');
    is_deeply([ grep { $_->{text} =~ /[\[\]]/ || !length $_->{text} } @{ $r->{macros} } ], [], '  with braces for brackets');
    is_deeply($r->{editorPreferences}, { hidenodenotes => $r->{editorPreferences}{hidenodenotes} ? 1 : 0 }, "  and the editors' own preference");
};

# ---- Messages ---------------------------------------------------------------

subtest 'mailbox' => sub {
    my ($me, $friend) = map { person("df-m$_") } 1 .. 2;
    my $group = $DB->getNode('edev', 'usergroup');
    my $say = sub { my ($n, %o) = @_; $DB->sqlInsert('message', { author_user => $friend->{node_id}, for_user => $me->{node_id}, msgtext => "hello $n", archive => 0, for_usergroup => 0, %o }); };
    $say->($_) for 1 .. 27;
    $say->('archived', archive => 1);
    $say->('group', for_usergroup => $group->{node_id});
    $DB->sqlInsert('message_outbox', { author_user => $me->{node_id}, msgtext => 'you said "hi" to someone', archive => 0 });

    my $r = ask('df-m1' => '/api/messages/mailbox');
    is(scalar @{ $r->{messages} }, 25, 'the first page of the inbox');
    is_deeply([ @$r{qw(inbox_count archived_count outbox_count page_size)} ], [ 28, 1, 1, 25 ], '  and how many there are of each');
    is_deeply($r->{usergroups}, [ { node_id => 0 + $group->{node_id}, title => 'edev' } ], '  and the usergroup that wrote');
    is_deeply($r->{bots}, [], '  and no bots');

    $r = ask('df-m1' => '/api/messages/mailbox?outbox=1');
    is(scalar @{ $r->{messages} }, 1, 'or what they sent');
    like($r->{messages}[0]{msgtext}, qr/you said/, '  in their words');
    is($r->{inbox_count}, 28, '  with the same counts');
    is(ask('df-m2' => '/api/messages/mailbox')->{inbox_count}, 0, "someone else's is their own");
};

subtest "bots' inboxes, and usergroups" => sub {
    my $config = $APP->getVars($DB->getNode('bot inboxes', 'setting'));
    my @bots   = sort { lc $a cmp lc $b } grep { $DB->getNode($_, 'user') } keys %$config;
    is_deeply(titles(ask(admin => '/api/messages/mailbox')->{bots}), \@bots, 'an admin has them all');
    my $theirs = [ grep { my $g = $DB->getNode($config->{$_}, 'usergroup'); $g && $DB->isApproved($who{editor}, $g) } @bots ];
    ok(@$theirs && @$theirs < @bots, 'an editor has some');
    is_deeply(titles(ask(editor => '/api/messages/mailbox')->{bots}), $theirs, "  those of the groups they're in");
    is_deeply(ask(developer => '/api/messages/mailbox')->{bots}, [], 'a developer has none');
    ok((grep { $_ eq 'Content Editors' } @{ titles(ask(editor => '/api/messages/mailbox')->{usergroups}) }), 'groups they belong to are offered with or without mail');
};

# ---- The rest ---------------------------------------------------------------

subtest 'drafts' => sub {
    my $me = person('df-draft');
    push @made, map { $DB->insertNode("df draft $_ $$", 'draft', $me, { doctext => "text $_" }) } 1 .. 2;
    my $r = ask('df-draft' => '/api/drafts');
    is_deeply([ sort @{ titles($r->{drafts}) } ], [ map { "df draft $_ $$" } 1 .. 2 ], 'their own');
    is($r->{prefer_raw_html}, 0, '  in the rich editor');
    set_vars($me, tiptap_editor_raw => 1);
    is(ask('df-draft' => '/api/drafts')->{prefer_raw_html}, 1, '  or as HTML, if they last used that');
};

subtest 'macros' => sub {
    set_vars(person('df-macro'), chatmacro_hi => "/say one\n/say two", chatmacro_a => 'x', votesafety => 1);
    is_deeply(ask('df-macro' => '/api/preferences/macros'), { success => 1, macros => [ { name => 'a', text => 'x' }, { name => 'hi', text => "/say one\n/say two" } ] }, 'by name');
    is_deeply(ask(guest => '/api/preferences/macros')->{macros}, [], 'a guest has none');
};

subtest 'odds and ends' => sub {
    is(ask(developer => '/api/edev_faq')->{is_edev}, 1, 'a developer is in edev');
    is(ask($_ => '/api/edev_faq')->{is_edev}, 0, "  and the $_ is not") for qw(guest member editor);
    my $in_edev = $DB->isApproved($who{admin}, $DB->getNode('edev', 'usergroup'), 'nogods') ? 1 : 0;
    is(ask(admin => '/api/edev_faq')->{is_edev}, $in_edev, "  nor an admin who hasn't joined");

    my $help = ask(guest => '/api/chatterbox_help_topics');
    is($help->{helpuser}{title}, 'Virgil', 'Virgil answers /help');
    is_deeply($help->{helptopics}, $APP->getVars($DB->getNode('help topics', 'setting')), '  with these');

    person('df-pic', email => 'df-pic@example.com');
    my $pics = ask('df-pic' => '/api/your_gravatar')->{gravatars};
    is_deeply([ map { $_->{size} } @$pics ], [ 16, 32, 64, 128 ], 'a gravatar in four sizes');
    is_deeply([ map { $_->{style} } @{ $pics->[0]{urls} } ], [qw(default identicon monsterid wavatar)], '  and four styles');
    my $hash = md5_hex('df-pic@example.com');
    like($pics->[1]{urls}[2]{url}, qr/\Q$hash\E\?d=monsterid&s=32\z/, '  of their address');

    set_vars($who{'df-pic'}, customstyle => 'body { color: red }', noteletRaw => 'buy <b>milk</b>');
    is(ask('df-pic' => '/api/customstyle')->{customstyle}, 'body { color: red }', 'their styles');
    is(ask('df-pic' => '/api/notelet')->{notelet_raw}, 'buy <b>milk</b>', 'their notelet');
    is(ask(guest => '/api/notelet')->{notelet_raw}, '', '  and an empty one for a guest');
    is(ask('df-pic' => '/api/nodebackup')->{available}, 0, 'no backups in development');

    my $r = ask('df-pic' => '/api/achievements');
    is($r->{achieved_count}, 0, 'someone new has earned nothing');
    is($r->{total_count}, scalar @{ $r->{unachieved} }, '  out of all there are');
    is($DB->sqlSelect('COUNT(*)', 'achieved', "achieved_user=$who{'df-pic'}{node_id}"), 0, '  and looking awards nothing');
};

subtest 'page of cool' => sub {
    my $editors = titles(ask(guest => '/api/page_of_cool/editors')->{editors});
    is_deeply($editors, [ sort { lc $a cmp lc $b } @$editors ], 'editors by name');
    my %listed; $listed{$_}++ for @$editors;
    is_deeply([ grep { $listed{$_} > 1 } keys %listed ], [], '  each once');
    ok($listed{root} && $listed{genericeditor}, '  gods and Content Editors both');
    is_deeply([ grep { $listed{$_} } 'Cool Man Eddie', 'EDB', 'Webster 1913', 'Klaproth', 'PadLock' ], [], '  and no bots');
    is(ask(guest => '/api/page_of_cool/coolnodes?offset=0')->{pagination}{offset}, 0, 'the cooled nodes start at the start');
};

subtest "sign up has what the form needs" => sub {
    my $id = $DB->getNode('Sign up', 'superdoc')->{node_id};
    my $state = ask(guest => "/api/pagestate?node_id=$id");
    is_deeply([ sort keys %{ $state->{recaptcha} || {} } ], [qw(enabled publicKey)], "the reCAPTCHA settings are on a guest's page");
};

done_testing;
