package Everything::PureGates;

use strict;
use warnings;

=head1 NAME

Everything::PureGates - the pure-gate page whitelist (data only)

=head1 DESCRIPTION

Many React pages are pure gates: their server side is nothing but a static contentData payload
(C<{ type =E<gt> ... }>, plus at most static layout config) -- the React component and its API own
everything. Rather than a dedicated C<Everything::Page::*> module each, they are listed here (#4513).

Two consumers read this registry:

=over

=item * L<Everything::Controller>'s C<_build_page_table> -- slots a generic L<Everything::PureGatePage>
instance into the PAGE_TABLE for each entry, so C<page_class> resolves it (permission + display).

=item * L<Everything::Application>'s C<buildNodeInfoStructure> -- emits the payload as C<contentData>
when there is no C<Everything::Page::$name> module.

=back

This is a leaf data module with no dependencies on purpose, so both consumers (one of which is core
C<Application>) can read it without a circular use.

Keys are the normalized page name (see L<Everything::Controller/title_to_page>: lowercase, non-word
runs collapsed to single underscores). Values are the static contentData. C<buildNodeInfoStructure>
auto-adds C<type =E<gt> $page_name>, so an entry only needs C<type> when it differs from the name
(e.g. the horizontal reputation graph reuses the C<reputation_graph> component with a layout flag),
and may be C<{}> when the name IS the type.

An entry may also carry C<security =E<gt> 'StaffOnly'>: the L<Everything::Security> role that decides
who may see the page (NoGuest, StaffOnly, StaffOrDeveloper; none means anyone). It is not part of the
payload: C<registry()> never includes it, and C<security($name)> returns it. A role we don't have
closes the page to everyone. The page's node type can narrow this further, and its API still checks on
its own.

=cut

my %REGISTRY = (
    # Content reports (#4511) -- data comes from Everything::API::content_reports.
    content_reports => { type => 'content_reports' },

    # Reputation graph pair (#4504) -- one React component, layout selects table vs chart. The
    # horizontal node reuses the reputation_graph component, so its type is overridden here.
    reputation_graph            => { type => 'reputation_graph', layout => 'vertical' },
    reputation_graph_horizontal => { type => 'reputation_graph', layout => 'horizontal' },

    # User search (#4506) -- React reads ?usersearch/orderby/page/filterhidden and calls the API.
    everything_user_search => { type => 'everything_user_search' },

    # Bestow admin-tool family (#4508/#4509) -- AdminBestowTool owns flavor text + permission tier.
    bestow_cools          => { type => 'bestow_cools' },
    bestow_easter_eggs    => { type => 'bestow_easter_eggs' },
    enrichify             => { type => 'enrichify' },
    fiery_teddy_bear_suit => { type => 'fiery_teddy_bear_suit' },
    giant_teddy_bear_suit => { type => 'giant_teddy_bear_suit' },
    superbless            => { type => 'superbless' },
    xp_superbless         => { type => 'xp_superbless' },
    the_well_of_cool      => { type => 'the_well_of_cool' },

    # JS-only toys / static pages (#4517): the whole page is a client-side widget or a static
    # document -- the server has nothing to add. The name IS the type, so the payload is empty
    # ({} -> buildNodeInfoStructure auto-adds type => the page name).
    e2_color_toy              => {},
    wharfinger_s_linebreaker  => {},
    text_formatter            => {},
    word_messer_upper         => {},
    zenmastery                => {},
    everything_quote_server   => {},
    oblique_strategies_garden => {},
    teddisms_generator        => {},
    e2_marble_shop            => {},
    e2_source_code_formatter  => {},
    between_the_cracks        => {},
    suspension_info           => {},
    e2_word_counter           => {},

    # Static docs / poll pages (#4520): pure gates, name == type, no payload.
    about_nobody                           => {},
    e2_acceptable_use_policy               => {},
    online_only_msg                        => {},
    ask_everything_do_i_have_the_swine_flu => {},
    everything_poll_archive                => {},
    everything_poll_directory              => {},
    everything_user_poll                   => {},

    # "Is it <holiday> yet" (#4520): all five share the IsItHoliday component, selected by occasion.
    is_it_christmas_yet       => { occasion => 'xmas' },
    is_it_halloween_yet       => { occasion => 'halloween' },
    is_it_new_year_s_day_yet  => { occasion => 'nyd' },
    is_it_new_year_s_eve_yet  => { occasion => 'nye' },
    is_it_april_fools_day_yet => { occasion => 'afd' },

    # Static config payload (#4520).
    spam_cannon => { max_recipients => 20 },

    # Content generators + permission_denied (#4522): the quote arrays / the message string moved
    # into their React components (RandomText WIT map, PermissionDenied), leaving pure { type } gates.
    fezisms_generator   => {},
    piercisms_generator => {},
    permission_denied   => {},

    # Report controllers (#4524): the params + queries moved to Everything::API::*; each Page is a
    # pure gate, React reads the filters off the URL and fetches the API.
    writeups_by_type    => {},
    nodes_of_the_year   => {},
    my_big_writeup_list => {},

    # User-activity reports (#4526): params + queries moved to Everything::API::*.
    homenode_inspector      => {},
    caja_de_arena           => {},
    everything_s_best_users => {},

    # Node-notes + editor reports (#4528).
    recent_node_notes    => {},
    node_notes_by_editor => {},
    editor_endorsements  => {},

    # Admin investigation tools (#4530).
    ip_hunter       => {},
    who_killed_what => {},
    voting_data     => {},

    # Numbered new-nodes lists -- all served by /api/newnodes, count in React (#4537).
    25                   => {},
    everything_new_nodes => {},
    e2n                  => {},
    enn                  => {},
    ekn                  => {},

    # Recommendation engines + noding speedometer (#4539).
    do_you_c_what_i_c  => {},
    the_recommender    => {},
    noding_speedometer => {},

    # Usergroup content viewers (#4541).
    usergroup_discussions     => {},
    usergroup_message_archive => {},

    # News weblogs (#4543). The News-for-Noders node is named
    # news_for_noders_stuff_that_matters but its React document type is the shorter
    # 'news_for_noders', so override the emitted type here.
    news_for_noders_stuff_that_matters => { type => 'news_for_noders' },
    news_archives                      => {},

    # Statistics + leaderboard reports (#4546): read-only aggregates moved to Everything::API::*.
    # The source nodes' types carry the access level, and since a pure gate serves the page to
    # anyone (/api/pagestate bypasses node perms), each API re-asserts it -- the API is the real
    # boundary: restricted_superdoc -> admin, oppressor_superdoc -> editor, superdoc -> public.
    everything_statistics       => {},   # restricted_superdoc -> admin
    user_statistics             => {},   # restricted_superdoc -> admin
    everything_s_richest_noders => {},   # restricted_superdoc -> admin
    everything_s_biggest_stars  => {},   # superdoc           -> public
    level_distribution          => {},   # superdoc           -> public
    everything_s_best_writeups  => {},   # oppressor_superdoc -> editor

    # Registries reports (#4548): login-required (NoGuest) superdocs; each API returns state:'guest'
    # for guests. include_empty is read off the URL in React and passed to /api/the_registries.
    the_registries          => {},
    registry_information    => {},
    recent_registry_entries => {},

    # Rest of the registry family (#4550): popular_registries (public report) + create_a_registry
    # (the level-8 create gate; input-style options are React config, creation is /api/node/create).
    popular_registries => {},
    create_a_registry  => {},

    # Directory / index report pages (#4557). everything_publication_directory is an
    # oppressor_superdoc, but it has always carried its own narrower gate in code (thepub usergroup
    # OR admin), which the API preserves -- an explicit gate beats the type default.
    everything_data_pages            => {},   # superdoc           -> public
    edev_documentation_index         => {},   # superdoc           -> public listing
    everything_document_directory    => {},   # superdoc           -> NoGuest, perms scope the types
    everything_publication_directory => {},   # oppressor_superdoc -> thepub || admin (in-code gate)

    # The login page (#4895): React reads ?return= and the signed-in state; sign-in is
    # /api/sessions/create. (The old op=login form post it used to report on is gone.)
    login => {},

    # Display text moved to React (#4781). Who may use each staff tool comes from the user prop, and
    # its API asks again.
    mark_all_discussions_as_read => {},   # /api/markdiscussionsread         -> editor, admin
    nate_s_secret_unborg_doc     => {},   # /api/nate_s_secret_unborg_doc    -> admin
    the_tokenator                => {},   # /api/the_tokenator               -> admin
    e2_full_text_search          => { type => 'full_text_search' },

    # Trivial Page modules (#4776). Quick Rename, the Nodeshell Hopper and the Costume Remover are also
    # oppressor_superdocs; E2 Collaboration Nodes is a plain superdoc, so its role is the only gate.
    what_to_do_if_e2_goes_down => {},
    reset_password             => { resetPassword => { validForMinutes => 20 } },
    costume_remover            => { security => 'StaffOnly' },
    e2_collaboration_nodes     => { security => 'StaffOnly' },
    quick_rename               => { security => 'StaffOnly', quickRename => { maxItems => 10 } },
    the_nodeshell_hopper       => { security => 'StaffOnly', nodeshellHopper => {} },

    # Pages that read URL parameters (#4789): React reads them (react/utils/urlParams.js) and asks
    # an API, which decides who may see what.
    buffalo_generator           => {},
    buffalo_haiku_generator     => {},
    display_categories          => {},   # superdoc            -> public
    dr_nate_s_secret_lab        => {},   # restricted_superdoc -> admin
    e2_rot13_encoder            => {},   # superdoc            -> public
    historical_iron_noder_stats => {},   # superdoc            -> public
    ip2name                     => {},   # restricted_superdoc -> admin
    node_heaven_title_search    => {},   # restricted_superdoc -> admin
    node_parameter_editor       => {},   # restricted_superdoc -> admin
    renunciation_chainsaw       => {},   # oppressor_superdoc  -> editor
    security_monitor            => {},   # oppressor_superdoc  -> editor; two kinds of entry admin
    simple_usergroup_editor     => {},   # superdoc            -> whoever may edit a group
    show_user_vars              => {},   # superdoc            -> NoGuest; admin, or edev for themselves
    the_borg_clinic             => {},   # restricted_superdoc -> admin
    the_node_crypt              => {},   # restricted_superdoc -> admin
    the_old_hooked_pole         => {},   # restricted_superdoc -> admin
    topic_archive               => {},   # superdoc            -> NoGuest
    usergroup_picks             => {},   # superdoc            -> NoGuest; staff groups' lists editor
    who_is_doing_what           => {},   # oppressor_superdoc  -> admin (always checked by the page)
    the_everything2_voting_experience_system => { type => 'voting_experience_system' },

    # The last pages that read their address. The staff ones are oppressor_superdocs except for Manna
    # from Heaven, a plain superdoc whose role is its only gate; the member ones are in %NO_GUEST.
    a_year_ago_today   => {},   # superdoc            -> public
    altar_of_sacrifice => {},   # oppressor_superdoc  -> editor
    confirm_password   => {},   # superdoc            -> public
    fresh_blood        => {},   # oppressor_superdoc  -> editor
    freshly_bloodied   => {},   # oppressor_superdoc  -> editor
    golden_trinkets    => {},   # superdoc            -> NoGuest; someone else's admin
    log_archive        => {},   # superdoc            -> public
    manna_from_heaven  => { security => 'StaffOnly' },
    silver_trinkets    => {},   # superdoc            -> NoGuest; someone else's admin
    site_trajectory    => {},   # superdoc            -> NoGuest
    site_trajectory_2  => { type => 'site_trajectory' },
    the_catwalk        => {},   # superdoc            -> NoGuest
    your_ignore_list   => {},   # superdoc            -> NoGuest; someone else's admin or chanop
    your_nodeshells    => {},   # superdoc            -> NoGuest

    # Pages that sent nothing but their type.
    e2node_reparenter          => { security => 'StaffOnly', type => 'magical_writeup_reparenter' },   # restricted_superdoc -> admin
    magical_writeup_reparenter => { security => 'StaffOnly' },                                         # oppressor_superdoc  -> editor
    everything_poll_creator    => {},                                                                  # superdoc            -> NoGuest
    the_oracle                 => { classic_mode => 0 },                                               # oppressor_superdoc  -> editor
    the_oracle_classic         => { classic_mode => 1, type => 'the_oracle' },                         # restricted_superdoc -> admin
    usergroup_press_gang       => { type => 'simple_usergroup_editor' },                               # restricted_superdoc -> admin

    # Pages that loaded their data on the server: staff lists and tools, and members' own numbers. The
    # member ones are in %NO_GUEST.
    create_node                       => {},                              # restricted_superdoc -> admin
    drafts_for_review                 => {},                              # superdoc            -> NoGuest; the notes editor
    e2_penny_jar                      => {},                              # superdoc            -> NoGuest
    everything_s_obscure_writeups     => {},                              # superdoc            -> NoGuest
    go_outside                        => {},                              # superdocnolinks     -> NoGuest
    gp_optouts                        => {},                              # restricted_superdoc -> admin
    ip_blacklist                      => {},                              # restricted_superdoc -> admin
    klaproth_van_lines                => {},                              # restricted_superdoc -> admin
    mass_ip_blacklister               => {},                              # restricted_superdoc -> admin
    my_recent_writeups                => {},                              # superdoc            -> NoGuest
    new_user_images                   => { security => 'StaffOnly' },     # restricted_superdoc -> admin
    node_forbiddance                  => {},                              # restricted_superdoc -> admin
    nodetype_changer                  => {},                              # restricted_superdoc -> admin
    pit_of_abomination                => {},                              # superdoc            -> NoGuest
    random_nodeshells                 => {},                              # superdoc            -> NoGuest
    recalculated_users                => { security => 'StaffOnly' },     # oppressor_superdoc  -> editor
    recent_users                      => {},                              # oppressor_superdoc  -> editor
    usergroup_attendance_monitor      => {},                              # restricted_superdoc -> admin
    usergroup_message_archive_manager => {},                              # restricted_superdoc -> admin
    users_with_infravision            => {},                              # restricted_superdoc -> admin
    viewvars                          => { type => 'show_user_vars', viewvars_mode => 1 },   # restricted_superdoc -> admin
    voting_oracle                     => {},                              # superdoc            -> NoGuest
    what_does_what                    => { security => 'StaffOnly' },     # oppressor_superdoc  -> editor; two sections admin
    wheel_of_surprise                 => {},                              # superdoc            -> NoGuest
    your_filled_nodeshells            => {},                              # superdoc            -> NoGuest
    your_insured_writeups             => { security => 'StaffOnly' },     # superdoc

    # Members' tools and numbers, and the staff tools that loaded a little data.
    create_room       => {},   # superdoc            -> NoGuest
    decloaker         => {},   # superdoc            -> NoGuest
    e2_bouncer        => {},   # superdoc            -> public; the tool is for chanops
    edit_weblog_menu  => {},   # superdoc            -> NoGuest
    feed_edb          => {},   # restricted_superdoc -> admin
    node_tracker      => {},   # superdoc            -> NoGuest
    recalculate_xp    => {},   # superdoc            -> NoGuest; someone else's admin
    sanctify_user     => {},   # superdoc            -> NoGuest
    super_mailbox     => {},   # superdoc            -> whoever may read a mailbox
    the_costume_shop  => {},   # superdoc            -> NoGuest
    websterbless      => {},   # oppressor_superdoc  -> editor
    everything2_user_relations_e2contact_and_chanops => { type => 'user_relations' },   # oppressor_superdoc -> editor

    # Lists and numbers that only loaded data.
    available_rooms           => {},   # superdoc            -> public
    bad_spellings_listing     => {},   # superdoc            -> public
    bounty_hunters_wanted     => {},   # superdoc            -> public
    cache_dump                => {},   # restricted_superdoc -> admin
    clientdev_home            => {},   # superdoc            -> public; the weblog is for clientdev
    database_lag_o_meter      => {},   # superdoc            -> public
    e2_sperm_counter          => {},   # superdoc            -> public
    e2_staff                  => {},   # superdoc            -> public
    everything_finger         => {},   # superdoc            -> public
    everything_i_ching        => {},   # superdoc            -> public
    everything_s_most_wanted  => {},   # superdoc            -> public; posting is by level
    iron_noder_progress       => {},   # superdoc            -> public
    list_html_tags            => {},   # superdoc            -> public
    nodeshells                => {},   # superdoc            -> public
    theme_nirvana             => {},   # superdoc            -> public

    # A member's own things, and the help pages beside them. Settings and the mailbox open on the tab the
    # page is named for; Settings shows the Admin tab to editors only.
    chatterbox_help_topics => {},   # superdoc -> public
    cool_archive           => {},   # superdoc -> public
    drafts                 => {},   # superdoc -> NoGuest
    e2_editor_beta         => {},   # superdoc -> NoGuest
    edev_faq               => {},   # superdoc -> public
    macro_faq              => {},   # superdoc -> public
    message_inbox          => {},   # superdoc -> NoGuest
    message_outbox         => { type => 'message_inbox', defaultTab => 'outbox' },   # superdoc -> NoGuest
    my_achievements        => {},   # superdoc -> NoGuest
    node_backup            => {},   # superdoc -> NoGuest
    notelet_editor         => {},   # superdoc -> public
    page_of_cool           => {},   # superdoc -> public
    settings               => {},   # superdoc -> NoGuest
    admin_settings         => { type => 'settings', defaultTab => 'admin' },      # superdoc -> NoGuest
    advanced_settings      => { type => 'settings', defaultTab => 'advanced' },   # superdoc -> NoGuest
    nodelet_settings       => { type => 'settings', defaultTab => 'nodelets' },   # superdoc -> NoGuest
    old_writeup_settings   => { type => 'settings', defaultTab => 'advanced' },   # superdoc -> NoGuest
    sign_up                => {},   # superdoc -> public
    style_defacer          => {},   # superdoc -> NoGuest
    your_gravatar          => {},   # superdoc -> NoGuest

    # The last pages that loaded their data on the server. GNL is List Nodes of Type for admins.
    alphabetizer          => {},   # superdoc            -> public
    blind_voting_booth    => {},   # superdoc            -> NoGuest
    create_category       => {},   # superdoc            -> NoGuest
    e2_gift_shop          => {},   # superdoc            -> NoGuest
    everything2_elsewhere => {},   # superdoc            -> public
    gnl                   => {},   # restricted_superdoc -> admin
    ipfrom                => {},   # superdoc            -> public
    list_nodes_of_type    => {},   # superdoc            -> public; the list is for editors and developers
    server_telemetry      => { security => 'StaffOnly' },   # oppressor_superdoc -> editor
    sql_prompt            => {},   # restricted_superdoc -> admin; the console is for two of them

    # The full-screen chat pages. pagenodelets are the panels across the top: Notifications (1930708, for
    # those who have it in their sidebar), New Writeups (263) and Messages (2044453).
    chatterlight         => { standalone => \1, pagenodelets => [ 1930708, 2044453 ] },        # fullpage -> NoGuest
    chatterlight_classic => { standalone => \1, pagenodelets => [2044453] },                   # fullpage -> NoGuest
    chatterlighter       => { standalone => \1, pagenodelets => [ 1930708, 263, 2044453 ] },   # fullpage -> NoGuest
);

# Pure gates that need a signed-in member (#4895): the same as security => 'NoGuest' on the entry. A
# guest is sent to the login page and brought back after signing in. Each API still refuses guests on
# its own; this only decides what the page does.
my %NO_GUEST = map { $_ => 1 } qw(
    noding_speedometer
    create_a_registry
    everything_document_directory
    everything_publication_directory
    the_registries
    registry_information
    recent_registry_entries
    my_big_writeup_list
    usergroup_discussions
    usergroup_message_archive
    between_the_cracks
    show_user_vars
    topic_archive
    usergroup_picks
    everything_poll_creator
    golden_trinkets
    silver_trinkets
    site_trajectory
    site_trajectory_2
    the_catwalk
    your_ignore_list
    your_nodeshells
    drafts_for_review
    e2_penny_jar
    everything_s_obscure_writeups
    go_outside
    my_recent_writeups
    pit_of_abomination
    random_nodeshells
    viewvars
    voting_oracle
    wheel_of_surprise
    your_filled_nodeshells
    create_room
    decloaker
    edit_weblog_menu
    node_tracker
    recalculate_xp
    sanctify_user
    the_costume_shop
    drafts
    e2_editor_beta
    message_inbox
    message_outbox
    my_achievements
    node_backup
    settings
    admin_settings
    advanced_settings
    nodelet_settings
    old_writeup_settings
    style_defacer
    your_gravatar
    blind_voting_booth
    create_category
    e2_gift_shop
    chatterlight
    chatterlight_classic
    chatterlighter
);

# The security field comes out of the payloads here, once, so nothing that reads registry() can send
# it to the browser.
my %SECURITY = map { $_ => 'NoGuest' } keys %NO_GUEST;
foreach my $name (keys %REGISTRY) {
    next unless exists $REGISTRY{$name}{security};
    $SECURITY{$name} = delete $REGISTRY{$name}{security};
}

sub registry { return \%REGISTRY; }
sub no_guest { return \%NO_GUEST; }

# The Everything::Security role for a gate. An empty one is returned as it is, for PureGatePage to
# refuse; only a gate that names none is open to anyone.
sub security {
    my ($name) = @_;
    return exists $SECURITY{$name} ? $SECURITY{$name} : 'Permissive';
}

1;
