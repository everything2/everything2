use Object::Pad;

class Everything::PageState;

use namespace::autoclean;

use Everything::Assets;
use Everything::Chat;
use Everything::Constants;
use Everything::Dates;
use Everything::Globals;
use Everything::Messages;
use Everything::Notelet;
use Everything::OtherUsers;
use Everything::PureGatePage;
use Everything::PureGates;
use Everything::SourceMap;
use Everything::Settings;

=head1 NAME

Everything::PageState - what React is given to draw a page from (C<window.e2>)

=head1 SYNOPSIS

  my $e2 = Everything::PageState->new(request => $REQUEST, node => $node)->data($content);

=head1 DESCRIPTION

It has two halves. C<viewer_data> depends on who is looking and not on the page: who they are, their settings,
and what's in most of their sidebar. It's the same for every guest, so guests get it from a cache
(L<Everything::DataStash::guestchrome>). C<page_data> is what's different from page to page.

Looking at a page changes some of a member's settings, which L<Everything::Controller> saves once the page is
made: C<borged> goes when their time is up, C<oldexp> and C<oldGP> are what their XP and GP were last time,
and C<nodetrail> is where they've been. C<viewer_data> comes first, as a page's own code may read them.

docs/spec/e2-global-state.md describes each key.

=cut

field $request :param;
field $node    :param;
field $user = $request->user;
field $settings = $user->VARS;

# The nodelets in their sidebar, and { nodelet id => 1 }
field @nodelets = @{$user->nodelets};
field %shown = map { $_->node_id => 1 } @nodelets;

# The method that finds each nodelet's data, for those that need any. A nodelet's own page shows it, so its data is
# there too. The ones in the second list depend on the page.
my %FOR_VIEWER = (
  Everything::Constants->NODELET_CURRENTUSERPOLL    => '_current_poll',
  Everything::Constants->NODELET_FAVORITENODERS     => '_favorite_noders',
  Everything::Constants->NODELET_FORREVIEW          => '_for_review',
  Everything::Constants->NODELET_MESSAGES           => '_messages',
  Everything::Constants->NODELET_MOSTWANTED         => '_most_wanted',
  Everything::Constants->NODELET_NEGLECTEDDRAFTS    => '_neglected_drafts',
  Everything::Constants->NODELET_NEWLOGS            => '_new_logs',
  Everything::Constants->NODELET_NOTELET            => '_notelet',
  Everything::Constants->NODELET_OTHERUSERS         => '_other_users',
  Everything::Constants->NODELET_RANDOMNODES        => '_random_nodes',
  Everything::Constants->NODELET_READTHIS           => '_read_this',
  Everything::Constants->NODELET_RECOMMENDEDREADING => '_recommended_reading',
  Everything::Constants->NODELET_STATISTICS         => '_statistics',
  Everything::Constants->NODELET_USERGROUPWRITEUPS  => '_usergroup_writeups',
);
my %FOR_PAGE = (
  Everything::Constants->NODELET_CATEGORIES          => '_categories',
  Everything::Constants->NODELET_EVERYTHINGDEVELOPER => '_developer',
  Everything::Constants->NODELET_NOTIFICATIONS       => '_notifications',
  Everything::Constants->NODELET_PERSONALLINKS       => '_personal_links',
  Everything::Constants->NODELET_QUICKREFERENCE      => '_quick_reference',
  Everything::Constants->NODELET_RECENTNODES         => '_recent_nodes',
);

=head1 METHODS

=head2 data($content)

All of it. $content is what the page itself shows (C<contentData>), from its controller. A page of the site
(a superdoc or one of its relatives) finds its own if there's none.

=cut

method data
{
  my ($content) = @_;
  my $viewer_data = $self->_kept_for_guests || $self->viewer_data;
  return { %$viewer_data, %{$self->page_data($content)} };
}

method _kept_for_guests
{
  return unless $user->is_guest;
  require Everything::DataStash::guestchrome;
  return Everything::DataStash::guestchrome->new->current_or_build;
}

=head2 viewer_data()

What depends only on who is looking.

=cut

method viewer_data
{
  my $local_assets = $self->CONF->use_local_assets;

  # First, as it can put them out of a room that's gone
  my $chatterbox = $self->_chatterbox;

  my %data = (
    guest              => $user->is_guest ? 1 : 0,
    user               => $self->_user,
    chatterbox         => $chatterbox,
    display_prefs      => $self->display_prefs($settings),
    hasMessagesNodelet => $shown{Everything::Constants->NODELET_MESSAGES} ? 1 : 0,
    nodeletorder       => [ map { lc($_->title) =~ tr/ /_/r } @nodelets ],
    use_local_assets   => $local_assets,
    assets_location    => $local_assets ? '' : $self->CONF->assets_location,
    lastCommit         => $self->CONF->last_commit,
    architecture       => $self->CONF->architecture,
    developerNodelet   => {},
  );
  $data{$_} = 1 foreach grep { $settings->{$_} } qw(noquickvote nonodeletcollapser);
  $data{collapsedNodelets} = $settings->{collapsedNodelets} =~ s/\bsignin\b//r if $settings->{collapsedNodelets};

  # On every page, whatever is in the sidebar: phones have New Writeups at the bottom of the screen
  $data{newWriteups} = $user->new_writeups;
  if ($user->is_guest) { $data{recaptcha} = $self->_recaptcha }
  else                 { $data{epicenter} = $self->_epicenter }

  return { %data, $self->_nodelets(%FOR_VIEWER) };
}

=head2 page_data($content)

What depends on the page.

=cut

method page_data
{
  my ($content) = @_;
  my $type = $node->type->title;

  my %data = (
    node_id       => $node->node_id,
    title         => $node->title,
    nodetype      => $type,
    softlink_from => $self->_softlink_from,
    pageheader    => $node->page_header($user),
    node          => {
      node_id      => $node->node_id,
      title        => $node->title,
      type         => $type,
      createtime   => Everything::Dates->epoch($node->NODEDATA->{createtime}),
      can_bookmark => _flag($node->allows('bookmark')),
    },
    $self->_came_from,
    $self->_nodelets(%FOR_PAGE),
  );
  %data = (%data, masterControl => $self->_master_control, currentUserId => $user->node_id) if $user->is_editor;

  %data = (%data, $content ? (contentData => $content) : $self->_page_content);
  $data{reactPageMode} = \1 if $data{contentData};
  return \%data;
}

=head2 display_prefs(\%settings)

The settings React reads for how things are shown.

=cut

my @HIDDEN_SECTIONS = ((map { "vit_hide$_" } qw(nodeinfo maintenance nodeutil list misc)),
  (map { "edn_hide$_" } qw(edev util)), (map { "rtn_hide$_" } qw(cwu edc nws)));

sub display_prefs
{
  my ($class, $vars) = @_;
  return {
    (map { $_ => $vars->{$_} || 0 } @HIDDEN_SECTIONS),
    num_newwus       => $vars->{num_newwus} || 20,
    nw_nojunk        => _flag($vars->{nw_nojunk}),
    # The page header leaves out who created an e2node for a viewer who hides it (#4733).
    hideauthore2node => _flag($vars->{hideauthore2node}),
  };
}

# True or false in JSON. A number would be drawn: {0 && ...} is "0" in React.
sub _flag { return $_[0] ? \1 : \0 }

method _nodelets
{
  my %method = @_;
  my @wanted = grep { $shown{$_} || $_ == $node->node_id } sort { $a <=> $b } keys %method;
  return map { my $find = $method{$_}; $self->$find } @wanted;
}

# --- About the viewer ---

method _user
{
  my $row = $user->NODEDATA;
  my %data = (
    node_id   => $row->{node_id},
    title     => $row->{title},
    admin     => _flag($user->is_admin),
    editor    => _flag($user->is_editor),
    chanop    => _flag($user->is_chanop),
    developer => _flag($user->has_role('developer')),
    guest     => _flag($user->is_guest),
    in_room   => $row->{in_room},
  );
  return \%data if $user->is_guest;

  return {
    %data,
    gp             => $row->{GP} || 0,
    gpOptOut       => _flag($settings->{GPoptout}),
    experience     => $row->{experience} || 0,
    level          => $user->level,
    votesleft      => $row->{votesleft} || 0,
    coolsleft      => int($settings->{cools} || 0),
    # Whether they want to be asked before a C! or a vote
    coolsafety     => int($settings->{coolsafety} || 0),
    votesafety     => int($settings->{votesafety} || 0),
    # Whether writeups leave out how long ago their author was here
    info_authorsince_off => int($settings->{info_authorsince_off} || 0),
    unreadMessages => Everything::Messages->new(user => $user)->count('inbox'),
  };
}

# borged is when they were borged, for the countdown. Guests can't chat, so there's no more for them.
method _chatterbox
{
  $user->end_borg_if_over($settings);
  my %data = (borged => int($settings->{borged} || 0), numborged => int($settings->{numborged} || 1));
  return \%data if $user->is_guest;

  if ($user->in_room)
  {
    my $room = $self->APP->node_by_id($user->in_room);
    $user->change_room(0, 'force') unless $room && $room->isa('Everything::Node::room');
  }

  my $messages_elsewhere = $shown{Everything::Constants->NODELET_MESSAGES};
  %data = (
    %data,
    publicChatterOff         => _flag($settings->{publicchatteroff}),
    chatSuspended            => _flag($user->is_suspended('chat')),
    easterEggs               => int($settings->{easter_eggs} || 0),
    messages                 => Everything::Chat->recent(room => $user->in_room, viewer => $user),
    showMessagesInChatterbox => $messages_elsewhere ? 0 : 1,
    %{Everything::Node::room->name_and_topic($user->in_room)},
  );
  $data{miniMessages} = Everything::Messages->new(user => $user)->inbox(limit => 5) unless $messages_elsewhere;
  return \%data;
}

# For the sign-up form
method _recaptcha
{
  my $on = $self->CONF->is_production || ($ENV{HTTP_HOST} // '') =~ /^development\.everything2\.com/;
  return { enabled => _flag($on), publicKey => $self->CONF->recaptcha_v3_public_key // '' };
}

# Sent to every member: without the nodelet it's a bar at the top of the page
method _epicenter
{
  my %data = (
    showEpicenterZen => _flag(!$shown{Everything::Constants->NODELET_EPICENTER}),
    localTimeUse     => _flag($settings->{localTimeUse}),
    userSettingsId   => $self->CONF->user_settings,
    helpPage         => $user->level < 2 ? 'E2 Quick Start' : 'Everything2 Help',
  );

  # What they've gained since the last page, which this remembers for the next. They aren't told of a loss.
  my $gained = $user->remembered_change($settings, 'oldexp', $user->experience);
  $data{experienceGain} = $gained if $gained > 0;
  $gained = $settings->{GPoptout} ? 0 : $user->remembered_change($settings, 'oldGP', $user->gp);
  $data{gpGain} = $gained if $gained > 0;

  my $now = time;
  $data{serverTime} = Everything::Dates->in_words($now, { localTime12hr => $settings->{localTime12hr} });
  $data{localTime}  = Everything::Dates->in_words($now, $settings) if $settings->{localTimeUse};
  return \%data;
}

# --- The nodelets that don't depend on the page ---

sub _reference { my ($node) = @_; return { node_id => $node->node_id, title => $node->title } }

# A list the cron job keeps ready
method _stash { return $self->DB->cached_stash($_[0]) }
method _stash_list { my $list = $self->_stash(@_); return ref $list eq 'ARRAY' ? $list : [] }

method _random_nodes { return (randomNodes => $self->_stash('randomnodes')) }
method _new_logs     { return (daylogLinks => $self->_stash('dayloglinks'), newLogs => $user->new_logs) }
method _messages     { return (messagesData => Everything::Messages->new(user => $user)->inbox(limit => 10)) }
method _other_users  { return (otherUsersData => Everything::OtherUsers->new(viewer => $user)->data) }

method _notelet { return $user->is_guest ? () : (noteletData => Everything::Notelet->for_sidebar($user, $settings)) }

# Drafts up for review, and those that have waited too long, are for editors
method _neglected_drafts { return $user->is_editor ? (neglectedDrafts => $self->_stash('neglecteddrafts')) : () }

method _for_review
{
  return (forReviewData => { isEditor => 0 }) unless $user->is_editor;
  return (forReviewData => { isEditor => 1, drafts => $self->DB->stashData('reviewdrafts') });
}

method _usergroup_writeups
{
  my $writeups = $user->usergroup_writeups;
  return $writeups ? (usergroupData => $writeups) : ();
}

# Cool writeups and staff picks. An entry is what React needs, or a node's id.
method _recommended_reading
{
  my %data = (coolnodes => [], staffpicks => []);
  foreach my $list (keys %data)
  {
    foreach my $entry (@{$self->_stash_list($list)})
    {
      my $id = $entry =~ /^\d+$/ ? $entry : undef;
      my $found = $id ? $self->APP->node_by_id($id) : undef;
      next if $id && !$found;
      push @{$data{$list}}, $found ? $found->json_reference : $entry;
    }
  }
  return %data;
}

# The same, with the site's news. Something unpublished since isn't news.
method _read_this
{
  my @news = grep { $_ && $_->type->title ne 'draft' } map { scalar $self->APP->node_by_id($_->{to_node}) } @{$self->_stash_list('frontpagenews')};
  return ($self->_recommended_reading, news => [ map { _reference($_) } @news ]);
}

method _statistics
{
  return if $user->is_guest;
  my $row = $user->NODEDATA;
  my ($xp, $writeups, $merit) = ($user->experience, $user->numwriteups, $row->{merit} || 0);
  my $everyone = Everything::Settings->named('hrstats');

  # What the next level takes: XP first, and then writeups
  my $xp_needed = $user->xp_to_level;

  return (statistics => {
    personal => {
      xp        => $xp,
      writeups  => $writeups,
      level     => $user->level,
      xpNeeded  => $xp_needed || undef,
      wusNeeded => $xp_needed ? undef : $user->writeups_to_level || undef,
      gp        => $user->gp,
      gpOptout  => $settings->{GPoptout} ? 1 : 0,
    },
    fun => {
      nodeFu         => $writeups > 0 ? sprintf('%.1f', $xp / $writeups) : '0.0',
      goldenTrinkets => $row->{karma} || 0,
      silverTrinkets => $row->{sanctity} || 0,
      stars          => $row->{stars} || 0,
      easterEggs     => $settings->{easter_eggs} || 0,
      tokens         => $settings->{tokens} || 0,
    },
    advancement => {
      merit       => sprintf('%.2f', $merit),
      lf          => sprintf('%.4f', $user->level_factor || 0),
      devotion    => int($writeups * $merit + .5),
      meritMean   => $everyone->{mean} || 0,
      meritStddev => $everyone->{stddev} || 0,
    },
  });
}

# The latest writeups by their favorite noders
method _favorite_noders
{
  return if $user->is_guest;
  my @latest;
  foreach my $writeup (@{$user->favorite_writeups(5)})
  {
    my $parent = $writeup->parent;
    push @latest, {
      %{_reference($writeup)},
      parent      => $parent->is_null ? undef : _reference($parent),
      author      => { node_id => int($writeup->author_user), title => $writeup->author->is_null ? 'Unknown' : $writeup->author->title },
      writeuptype => $writeup->writeuptype // '',
    };
  }
  return (favoriteWriteups => \@latest);
}

method _current_poll
{
  my $poll = Everything::Node::e2poll->current or return;
  my $row = $poll->NODEDATA;
  my $author = $self->APP->node_by_id($row->{poll_author});
  return (currentPoll => {
    %{_reference($poll)},
    poll_author    => $row->{poll_author},
    author_name    => $author ? $author->title : 'Unknown',
    question       => $row->{question},
    options        => [ split /\s*\n\s*/, $row->{doctext} ],
    poll_status    => $row->{poll_status},
    e2poll_results => [ split /,/, $row->{e2poll_results} || '' ],
    totalvotes     => $row->{totalvotes} || 0,
    userVote       => $poll->vote_of($user) // -1,
  });
}

# The five latest bounties, from four settings: { number => name } in the order they were posted, what each one
# wants and pays by name, and under 1 the last number given
method _most_wanted
{
  my ($order, $wanted, $reward, $last) = map { Everything::Settings->named($_) } 'bounty order', 'outlaws', 'bounties', 'bounty number';

  my @bounties;
  for (my $number = $last->{1} // 0; $number > 0 && @bounties < 5; $number--)
  {
    my $name = $order->{$number} // next;
    my $requester = $self->APP->node_by_name($name, 'user');
    push @bounties, {
      requester_id     => $requester ? $requester->node_id : undef,
      requester_name   => $name,
      outlaw_nodeshell => $wanted->{$name} || '',
      reward           => $reward->{$name} || '',
    };
  }
  return (bounties => \@bounties);
}

# --- About the page ---

# The e2node a softlink from this page starts at: the e2node itself, or a writeup's. 0 elsewhere, so following
# a link from any other page makes no softlink.
method _softlink_from
{
  return 0 if $user->is_guest;
  return int $node->node_id if $node->isa('Everything::Node::e2node');
  return $node->type->title eq 'writeup' ? int($node->NODEDATA->{parent_e2node} || 0) : 0;
}

# The e2node whose link or search led here (gotoNode sets softlinkedFrom). The search box starts with its title,
# so going back to it softlinks the other way too.
method _came_from
{
  my $from = $user->is_guest ? undef : $request->param('softlinkedFrom');
  return unless $from && $from =~ /\A\d+\z/;
  my $e2node = $self->APP->node_by_id($from);
  return $e2node && $e2node->isa('Everything::Node::e2node') ? (lastnode_title => $e2node->title) : ();
}

# What a page of the site shows. One that turns this user away never builds its data, whichever way it was
# asked for: the controller checks first, but /api/pagestate can come straight here (#4895).
method _page_content
{
  return unless $node->isa('Everything::Node::superdoc');
  my $name = $node->page_name;
  my $page = $request->page_class_instance || $self->_page($name) or return;
  my $allowed = $page->check_permission($request, $node)->allowed;
  my %content = (type => $name, %{($allowed ? $page->buildReactData($request) : undef) || {}});
  return (contentData => \%content) unless $allowed && $content{pagenodelets} && $page->isa('Everything::PureGatePage');

  # The full-screen chat pages show the inbox even if the sidebar doesn't, and the notifications only if it does
  my ($notifications, $messages) = (Everything::Constants->NODELET_NOTIFICATIONS, Everything::Constants->NODELET_MESSAGES);
  $content{pagenodelets} = [ grep { $_ != $notifications || $shown{$_} } @{$content{pagenodelets}} ];
  return (contentData => \%content, $shown{$messages} ? () : $self->_messages);
}

# A feed has a page class too, but nothing for React
method _page
{
  my ($name) = @_;
  my $class = "Everything::Page::$name";
  return $class->new if $class->can('buildReactData');
  my $content = Everything::PureGates->registry->{$name} or return;
  return Everything::PureGatePage->with_security(Everything::PureGates::security($name))->new(content => $content);
}

# The Master Control nodelet, which editors always have
method _master_control
{
  my ($id, $title, $type) = ($node->node_id, $node->title, $node->type->title);
  my ($month, $year) = (localtime)[4, 5];
  my %data = (
    adminSearchForm => {
      nodeId     => $id || '',
      nodeType   => $type,
      nodeTitle  => $title,
      serverName => $self->CONF->server_hostname,
      scriptName => $request->script_name,
    },
    ceSection => {
      currentMonth => $month,
      currentYear  => $year + 1900,
      isUserNode   => $type eq 'user',
      nodeId       => $id,
      nodeTitle    => $title,
      showSection  => ($settings->{epi_hideces} // 0) != 1,
    },
  );

  unless ($settings->{hidenodenotes})
  {
    my $notes = $node->editor_notes;
    $data{nodeNotesData} = { node_id => $id, node_title => $title, node_type => $type, notes => $notes, count => scalar @$notes };
  }
  return \%data unless $user->is_admin;

  $data{nodeToolsetData} = {
    nodeId         => $id,
    nodeTitle      => $title,
    nodeType       => $type,
    canDelete      => _flag($node->can_delete_node($user) && $type ne 'draft' && $type ne 'user'),
    currentDisplay => $request->param('displaytype') || 'display',
    hasHelp        => _flag($self->DB->sqlSelect('COUNT(*)', 'nodehelp', 'nodehelp_id=' . int $id)),
    isWriteup      => _flag($type eq 'writeup'),
    preventNuke    => _flag($node->parameter('prevent_nuke')),
  };
  $data{adminSection} = { isBorged => _flag($settings->{borged}), showSection => ($settings->{epi_hideadmins} // 0) != 1 };
  return \%data;
}

# --- The nodelets that depend on the page ---

# The categories this is in. Whoever may edit one may take things out of it.
method _categories
{
  my $categories = $node->categories(without_places => 1);
  $_->{can_remove} = $self->APP->node_by_id($_->{node_id})->can_edit($user) ? 1 : 0 foreach @$categories;
  return (currentNodeId => $node->node_id, nodeCategories => $categories);
}

# The files this page is made of, and edev's latest
method _developer
{
  return unless $user->has_role('developer');
  my $edev = $self->APP->node_by_name('edev', 'usergroup');
  return (developerNodelet => {
    page      => {},
    news      => { weblog_id => $edev->node_id, weblogs => [ map { $self->_news_item($_) } @{$edev->weblog($user, 10)} ] },
    sourceMap => Everything::SourceMap->of($node),
  });
}

method _news_item
{
  my ($post) = @_;
  my ($posted, $by) = @$post{qw(node linkedby)};
  return {
    %{_reference($posted)},
    type          => $posted->type->title,
    linkedtime    => $post->{linkedtime},
    linkedby_user => $by ? { %{_reference($by)}, type => $by->type->title } : { node_id => 0, title => 'Deleted user', type => 'deleteduser' },
  };
}

# With a link to its settings, except where those are
method _notifications
{
  my $here = $node->title eq 'Nodelet Settings' && $node->type->title eq 'superdoc';
  return (notificationsData => { notifications => $user->notifications, showSettings => $settings->{settings} || $here ? 0 : 1 });
}

# The titles they saved, up to 20 and 1000 letters. React works out whether this page can be added.
method _personal_links
{
  return if $user->is_guest;
  my ($letters, @links) = (0);
  foreach my $title (grep { /\S/ } split /<br>/, $settings->{personal_nodelet} || '')
  {
    $letters += length $title;
    last if @links >= 20 || $letters > 1000;
    push @links, $title;
  }
  return (personalLinks => \@links, currentNodeId => $node->node_id, currentNodeTitle => $node->title =~ s/(\S{16})/$1 /gr);
}

# What to look up elsewhere: this title, a writeup's e2node, or what was searched for
method _quick_reference
{
  my $title = $node->title;
  $title = $node->parent->title if $node->type->title eq 'writeup';
  $title = $request->param('node') if $title eq 'Findings:' || $title eq 'Nothing Found';
  return (quickRefSearchTerm => $title);
}

# Where they've been: up to nine pages, the latest first, and this one is on the list from the next page on
method _recent_nodes
{
  my %seen = ($node->node_id => 1);
  my @visited;
  foreach my $id (grep { /\A[1-9]\d*\z/ && !$seen{$_}++ } split /,/, $settings->{nodetrail} || '')
  {
    my $visited = $self->APP->node_by_id($id);
    next unless $visited && $visited->can_read_node($user);
    push @visited, $visited;
    last if @visited > 8;
  }
  $settings->{nodetrail} = join('', map { $_->node_id . ',' } $node, @visited);
  return (recentNodes => [ map { _reference($_) } @visited ]);
}

1;
