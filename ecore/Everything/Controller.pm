use Object::Pad;

class Everything::Controller;

use namespace::autoclean;
use Everything::Assets;
use Everything::Markup;
use Everything::Globals;
use Everything::HTTP;

use JSON ();
use Everything::HTML;
use Everything::HTMLShell;
use Everything::PageState;
use Everything::PureGates;
use Everything::PureGatePage;

# { page name => page object }, built the first time it's needed and then kept
field $page_table;
method PAGE_TABLE { return $page_table //= $self->_build_page_table }

sub _build_page_table
{
  my ($self) = @_;
  my $table = $self->APP->plugin_table("page");

  # Fall-through pure gates (#4513): a whitelisted skinny page that just emits a static React
  # payload gets a generic Everything::PureGatePage instance instead of a dedicated
  # Everything::Page::* module. A real module of the same name still wins (checked below), so this
  # is purely additive -- a page can be migrated by deleting its module + adding a registry entry.
  my $gates = Everything::PureGates::registry();
  foreach my $name (keys %$gates)
  {
    next if exists $table->{$name};
    # buildNodeInfoStructure auto-adds type => $name; mirror that here so page_class sees the same
    # contentData shape the client will (type defaults to the page name, registry payload overrides).
    my $class = Everything::PureGatePage->with_security(Everything::PureGates::security($name));
    $table->{$name} = $class->new(content => { type => $name, %{$gates->{$name}} });
  }

  return $table;
}

sub display
{
  my ($self, $REQUEST, $node) = @_;

  # Default display for nodetypes without specific controllers
  # Similar to SystemNode but simpler - shows basic node info
  my $author = $self->APP->node_by_id($node->NODEDATA->{author_user});

  my $content_data = {
    type => 'default_display',
    nodeId => $node->node_id,
    nodeTitle => $node->title,
    nodeType => $node->NODEDATA->{type}->{title},
  };

  # Add author if available
  if ($author) {
    $content_data->{author} = {
      node_id => $author->node_id,
      title => $author->title
    };
  }

  # Add createtime if available
  if ($node->NODEDATA->{createtime}) {
    $content_data->{createtime} = $node->NODEDATA->{createtime};
  }

  # Add doctext if this nodetype has it (documents, etc.)
  if (exists $node->NODEDATA->{doctext} && $node->NODEDATA->{doctext}) {
    $content_data->{doctext} = Everything::Markup->clean($node->NODEDATA->{doctext});
  }

  return $self->render_react_page($REQUEST, $node, $content_data);
}

sub edit
{
  my ($self, $REQUEST, $node) = @_;

  # Default edit - redirect to basicedit for nodetypes without specific edit forms
  # This provides a universal fallback that gods can use to edit any node type
  return $self->basicedit($REQUEST, $node);
}

sub xml
{
  my ($self, $REQUEST, $node) = @_;

  return $self->xml_not_readable unless $node->can_read_node($REQUEST->user);
  # A node the user may not read is shown as Permission Denied; as xml that's the error itself.
  return $self->xml_not_readable if $node->node_id == $self->CONF->permission_denied;

  my $xml = $node->to_xml();
  my $output = qq|<?xml version="1.0" standalone="yes"?>\n$xml|;

  return [$self->HTTP_OK, $output, {type => 'application/xml'}];
}

# The xml view follows the node's own read rule (can_read_node), as its display view does.
sub xml_not_readable
{
  my ($self) = @_;
  return [$self->HTTP_FORBIDDEN, qq|<?xml version="1.0" standalone="yes"?>\n<error>Permission denied</error>\n|,
    {type => 'application/xml'}];
}

# basicedit - Gods-only raw database field editor
# Available for all nodetypes via ?displaytype=basicedit
sub basicedit
{
  my ($self, $REQUEST, $node) = @_;
  my $user = $REQUEST->user;

  # Only gods can use basicedit
  unless ($user->is_admin) {
    # Redirect non-gods to regular display
    return $self->display($REQUEST, $node);
  }

  # Build content data for SystemNodeEditor React component
  # Use NODEDATA->{type}->{title} to avoid cache issues with $node->type
  my $content_data = {
    type => 'basicedit',
    node_id => $node->node_id,
    title => $node->title,
    nodeType => $node->NODEDATA->{type}->{title},
  };

  return $self->render_react_page($REQUEST, $node, $content_data);
}

# Every controller's React page: the page data for $node with $content_data as its contentData, in the
# page shell. Without $content_data the page keeps the contentData buildNodeInfoStructure found for it
# (a Page module's buildReactData, or a PureGates entry). %layout is anything else for layout().
sub render_react_page
{
  my ($self, $REQUEST, $node, $content_data, %layout) = @_;

  # Page modules read the node from the request
  $REQUEST->node($node);

  my $user = $REQUEST->user;
  my $e2 = $self->APP->buildNodeInfoStructure($node->NODEDATA, $user->NODEDATA, $user->VARS, $REQUEST->cgi, $REQUEST);
  if ($content_data)
  {
    $e2->{contentData} = $content_data;
    $e2->{reactPageMode} = \1;
  }

  my $html = $self->layout(%layout, e2 => $e2, REQUEST => $REQUEST, node => $node);
  return [$self->HTTP_OK, $html];
}

# What someone gets instead of a page they may not see: the login page, if the permission result (an
# Everything::Security role's check_permission) sends them there, or else Permission Denied. That one is
# shown where they are, as it is for a node they may not read (Everything::HTML::gotoNode).
sub refuse
{
  my ($self, $REQUEST, $permission) = @_;

  return [$self->HTTP_FOUND, '', {Location => $permission->redirect}] if $permission && $permission->redirect;

  my $denied = $self->APP->node_by_id($self->CONF->permission_denied);
  $REQUEST->node($denied);
  return $self->render_react_page($REQUEST, $denied);
}

sub layout
{
  my ($self, @p) = @_;
  my $params = {@p};
  my $REQUEST = $params->{REQUEST};
  my $node = $params->{node};

  # Stash the e2 blob so Everything::API::pagestate can serve the identical payload via the
  # facade (route-through-render). This is the single point where every controller-class
  # render hands off its fully-built blob (incl. the controller's contentData override).
  # Int-key coercion moved client-side (react/utils/normalizeE2 at the ingestion point) as the
  # #4381 interim -- the server hands the blob off untyped now. Undo: #4383. #4255.
  if ($REQUEST && ref($params->{e2}) eq 'HASH') {
    $REQUEST->pagestate_e2($params->{e2});
  }

  my $basesheet = $self->APP->node_by_name("basesheet","stylesheet");
  my $zensheet = $REQUEST->user->style;
  my $customstyle = Everything::Markup->clean($REQUEST->user->customstyle);
  my $printsheet = $self->APP->node_by_name("print","stylesheet");

  my $canonical_url = "https://".$self->CONF->canonical_web_server.$params->{node}->canonical_url;

  my $basesheet_url = $basesheet->cdn_link;
  my $zensheet_url = $zensheet->cdn_link;
  my $printsheet_url = $printsheet->cdn_link;

  # Check if user is using the default theme (Kernel Blue)
  # If so, skip loading the zensheet since basesheet already has Kernel Blue defaults
  my $default_style = $self->APP->node_by_name($self->CONF->default_style, "stylesheet");
  my $is_default_theme = ($zensheet->node_id == $default_style->node_id);

  if ($is_default_theme) {
    # Don't load a separate zensheet - basesheet has all Kernel Blue defaults
    $zensheet_url = '';
  }

  # Build body class - add writeuppage for e2node/writeup/draft like legacy container
  my $type_title = $node->type->title;
  my $body_class = '';
  if ($type_title eq 'e2node' || $type_title eq 'writeup' || $type_title eq 'draft') {
    $body_class = 'writeuppage ';
  }
  $body_class .= $type_title;

  # Build nodeletorder for React sidebar
  # For guest users, always use guest_nodelets config
  my $user_nodelets;
  if ($REQUEST->user->is_guest) {
    my $guest_nodelet_ids = $self->CONF->guest_nodelets || [];
    $user_nodelets = [];
    foreach my $nid (@$guest_nodelet_ids) {
      my $nodelet = $self->APP->node_by_id($nid);
      push @$user_nodelets, $nodelet if $nodelet;
    }
  } else {
    $user_nodelets = $REQUEST->user->nodelets || [];
  }

  my @nodeletorder = ();
  foreach my $nodelet (@$user_nodelets) {
    my $title = lc($nodelet->title);
    $title =~ s/ /_/g;
    push @nodeletorder, $title;
  }

  my $e2 = $params->{e2};
  $e2->{lastnode_id} = $params->{lastnode_id};
  $e2->{nodeletorder} = \@nodeletorder;

  # Pass collapsedNodelets from user preferences to frontend
  $e2->{collapsedNodelets} = $REQUEST->VARS->{collapsedNodelets} if $REQUEST->VARS->{collapsedNodelets};
  $e2->{collapsedNodelets} =~ s/\bsignin\b// if defined $e2->{collapsedNodelets} && $e2->{collapsedNodelets};

  # Developer nodelet for edev members
  my $nodelets_var = ($REQUEST->user->VARS && $REQUEST->user->VARS->{nodelets}) // '';
  if($e2->{user}->{developer} and $nodelets_var =~ /836984/)
  {
    my $edev = $self->APP->node_by_name("edev","usergroup");
    # htmlpages retired (#4361) -- the source map no longer references a display htmlpage.
    my $sourceMap = $self->APP->buildSourceMap($node->NODEDATA, undef);
    $e2->{developerNodelet} = {
      page => {},
      news => {weblog_id => $edev->node_id, weblogs => [ map { $self->_news_item($_) } @{$edev->weblog($REQUEST->user, 10)} ]},
      sourceMap => $sourceMap
    };
  }

  # Build shell parameters - controllers can override via $params->{shell_overrides}
  # Extract method calls to scalar context to avoid list context issues in hash assignment
  my $metadesc = $node->metadescription;
  my $react_bundle_url = Everything::Assets->url("react/main.bundle.js");
  my $favicon_url = Everything::Assets->url("static/favicon.ico");
  # Not in development, where the site has other addresses
  my $basehref_val = $REQUEST->is_guest && $self->CONF->is_production ? 'https://' . $self->CONF->canonical_web_server : '';

  my %shell_params = (
    node => $node,
    REQUEST => $REQUEST,
    e2_json => JSON->new->encode($e2),
    basesheet => $basesheet_url,
    zensheet => $zensheet_url,
    printsheet => $printsheet_url,
    customstyle => $customstyle // '',
    canonical_url => $canonical_url,
    react_bundle => $react_bundle_url,
    favicon => $favicon_url,
    metadescription => $metadesc,
    body_class => $body_class,
    basehref => $basehref_val,
    script_nonce => ($REQUEST->can('script_nonce') ? $REQUEST->script_nonce : ''),
  );

  # Keep search engines off pages with nothing of their own to index: the missing-node / search
  # results page (#4875) and Permission Denied (#4895). Pages that need a signed-in member never
  # get here for a guest -- Security::NoGuest sends them to the login page. Profiles of members who
  # haven't written anything are all but empty, and there are far more of them than of writers (#4965).
  # So are e2nodes nobody has written in (#5053).
  if ($node) {
    my $node_id = $node->node_id // 0;
    if ( $node_id == $self->CONF->search_results || $node_id == $self->CONF->permission_denied
      || ( $type_title eq 'user' && !$node->writeup_count )
      || ( $type_title eq 'e2node' && !@{ $node->group } ) ) {
      $shell_params{meta_robots_index} = 'noindex';
    }
  }

  # Allow controller overrides (e.g., meta_robots_index, meta_robots_follow, pagetitle)
  if ($params->{shell_overrides}) {
    %shell_params = (%shell_params, %{$params->{shell_overrides}});
  }

  # Generate HTML using HTMLShell (no more Mason!)
  my $shell = Everything::HTMLShell->new(%shell_params);

  # Stash the page <head> metadata PRODUCER so the React app can set <head> on client-side
  # navigation -- where there's no server render to emit it. Same producer the shell renders
  # the server <head> from, so the two never diverge. We stash the producer (not its computed
  # hashref): a normal pageload never calls ->as_hashref, so it pays nothing for the API path.
  # Everything::API::pagestate calls ->as_hashref and merges it into the blob it returns --
  # kept OUT of the inline hydration blob (the HTML <head> already carries it). #4255.
  if ($REQUEST) {
    $REQUEST->pagestate_meta($shell->page_metadata);
    $REQUEST->pagestate_e2($e2);
  }

  my $output = $shell->render();

  # Persist VARS changes made during buildNodeInfoStructure (oldGP, oldexp, etc.)
  unless ($REQUEST->is_guest) {
    my $USER = $REQUEST->user->NODEDATA;
    my $VARS = $REQUEST->user->VARS;
    Everything::setVars($USER, $VARS);
  }

  return $output;
}

# One of edev's latest, for the Developer nodelet
sub _news_item
{
  my ($self, $post) = @_;
  my ($node, $linker) = @$post{qw(node linkedby)};
  my $reference = sub { return { node_id => $_[0]->node_id, title => $_[0]->title, type => $_[0]->type->title } };
  return {
    %{$reference->($node)},
    linkedtime    => $post->{linkedtime},
    linkedby_user => $linker ? $reference->($linker) : { node_id => 0, title => 'Deleted user', type => 'deleteduser' },
  };
}

=head2 build_writeup_viewer_data($user)

Returns the user-permissions/preferences hash that any page rendering
C<react/components/WriteupDisplay.js> needs to thread through as the
C<user> prop. Single source of truth for the shape — the e2node, writeup,
and any future writeup-rendering controllers should call this rather than
hand-rolling their own block, otherwise a pref added in one path silently
breaks the others (see #4052 / #3613 for the historical drift).

Controllers can extend the returned hashref with controller-specific
fields (e.g. C<is_admin> on the standalone writeup page).

=cut

sub build_writeup_viewer_data
{
  my ($self, $user) = @_;

  my $VARS = $user->is_guest ? {} : ( $user->VARS || {} );
  my $coolsleft = $user->coolsleft || 0;
  my $votesleft = $user->votesleft || 0;
  return {
    node_id              => $user->node_id,
    title                => $user->title,
    is_guest             => $user->is_guest  ? 1 : 0,
    is_editor            => $user->is_editor ? 1 : 0,
    can_vote             => ( !$user->is_guest && $votesleft > 0 ) ? 1 : 0,
    can_cool             => ( !$user->is_guest && $coolsleft > 0 ) ? 1 : 0,
    coolsleft            => $coolsleft,
    votesleft            => int($votesleft),
    votesafety           => int( $VARS->{votesafety} || 0 ),
    coolsafety           => int( $VARS->{coolsafety} || 0 ),
    info_authorsince_off => int( $VARS->{info_authorsince_off} || 0 ),
  };
}

sub title_to_page
{
  my ($self, $title) = @_;

  $title = lc($title);
  $title =~ s/[\s\/\:\?\'\-\!\.]/_/g;
  $title =~ s/_+/_/g;
  $title =~ s/_$//g;
  return $title;
}

1;
