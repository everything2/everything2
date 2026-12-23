package Everything::Page::settings;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

use Everything::Constants;
use Everything::Node::stylesheet;

## no critic (RegularExpressions RequireExtendedFormatting RequireLineBoundaryMatching RequireDotMatchAnything)
## no critic (ValuesAndExpressions ProhibitMagicNumbers)

=head1 NAME

Everything::Page::settings - Unified Settings page

=head1 DESCRIPTION

Modern unified settings interface combining:
- Display preferences (visibility toggles, new writeups count)
- Nodelet order management (drag-and-drop)
- Advanced settings (future expansion)

=cut

# A numeric preference as an integer. Old accounts can hold legacy values such as "off",
# which int() would warn about; anything that isn't a number reads as 0.
sub _flag {
  my ($value) = @_;
  return ( defined $value && $value =~ /\A\s*-?\d+\s*\z/ ) ? int($value) : 0;
}

sub buildReactData
{
  my ($self, $REQUEST) = @_;

  my $APP = $self->APP;
  my $DB = $self->DB;
  my $user = $REQUEST->user;
  my $VARS = $REQUEST->VARS;

  # Get all user-facing preferences for Tab 1 (Settings)
  # Note: Force numeric context with int() to ensure JavaScript gets numbers, not strings
  my %settings_prefs;

  ## Look and Feel
  $settings_prefs{userstyle} = $VARS->{userstyle} || '';
  $settings_prefs{nogradlinks} = _flag($VARS->{nogradlinks});
  $settings_prefs{noquickvote} = _flag($VARS->{noquickvote});
  $settings_prefs{fxDuration} = _flag($VARS->{fxDuration});
  $settings_prefs{noreplacevotebuttons} = _flag($VARS->{noreplacevotebuttons});
  $settings_prefs{votesafety} = _flag($VARS->{votesafety});
  $settings_prefs{coolsafety} = _flag($VARS->{coolsafety});

  ## Your Writeups - Editing
  $settings_prefs{HideWriteupOnE2node} = int($VARS->{HideWriteupOnE2node} || 0);
  $settings_prefs{textareaSize} = _flag($VARS->{textareaSize});

  ## Your Writeups - Hints
  $settings_prefs{nohints} = _flag($VARS->{nohints});
  $settings_prefs{nohintSpelling} = _flag($VARS->{nohintSpelling});
  $settings_prefs{nohintHTML} = _flag($VARS->{nohintHTML});
  $settings_prefs{hintXHTML} = _flag($VARS->{hintXHTML});
  $settings_prefs{hintSilly} = _flag($VARS->{hintSilly});

  ## Other Users
  $settings_prefs{anonymousvote} = _flag($VARS->{anonymousvote});
  $settings_prefs{informmsgignore} = _flag($VARS->{informmsgignore});

  # Get all Advanced Settings preferences (Tab 2)
  my %advanced_prefs;

  ## Page Display
  $advanced_prefs{info_authorsince_off} = _flag($VARS->{info_authorsince_off});
  $advanced_prefs{hidemsgme} = _flag($VARS->{hidemsgme});
  $advanced_prefs{hidemsgyou} = _flag($VARS->{hidemsgyou});
  $advanced_prefs{hidevotedata} = _flag($VARS->{hidevotedata});
  $advanced_prefs{hidehomenodeUG} = _flag($VARS->{hidehomenodeUG});
  $advanced_prefs{hidehomenodeUC} = _flag($VARS->{hidehomenodeUC});
  $advanced_prefs{showrecentwucount} = _flag($VARS->{showrecentwucount});
  $advanced_prefs{hidelastnoded} = _flag($VARS->{hidelastnoded});
  $advanced_prefs{hideauthore2node} = int($VARS->{hideauthore2node} || 0);
  # '' = site default (key unset); 'none' = never hide; otherwise a number
  $advanced_prefs{repThreshold} = defined($VARS->{repThreshold}) ? "$VARS->{repThreshold}" : '';
  $advanced_prefs{repThreshold} = '0' if $advanced_prefs{repThreshold} =~ /^\s+$/;
  $advanced_prefs{noSoftLinks} = _flag($VARS->{noSoftLinks});
  $advanced_prefs{nosocialbookmarking} = _flag($VARS->{nosocialbookmarking});

  ## Information
  $advanced_prefs{no_notify_kill} = _flag($VARS->{no_notify_kill});
  $advanced_prefs{no_editnotification} = _flag($VARS->{no_editnotification});
  $advanced_prefs{no_coolnotification} = _flag($VARS->{no_coolnotification});
  $advanced_prefs{no_likeitnotification} = _flag($VARS->{no_likeitnotification});
  $advanced_prefs{no_bookmarknotification} = _flag($VARS->{no_bookmarknotification});
  $advanced_prefs{no_bookmarkinformer} = _flag($VARS->{no_bookmarkinformer});
  $advanced_prefs{anonymous_bookmark} = _flag($VARS->{anonymous_bookmark});
  # no_socialbookmarknotification / no_socialbookmarkinformer removed with the dead
  # socialBookmark notifier (#4332); see docs/user-vars-reference.md.
  $advanced_prefs{no_discussionreplynotify} = _flag($VARS->{no_discussionreplynotify});
  $advanced_prefs{hidelastseen} = _flag($VARS->{hidelastseen});

  ## Messages
  $advanced_prefs{sortmyinbox} = _flag($VARS->{sortmyinbox});
  $advanced_prefs{getofflinemsgs} = _flag($VARS->{getofflinemsgs});

  ## Miscellaneous
  $advanced_prefs{noTypoCheck} = _flag($VARS->{noTypoCheck});
  $advanced_prefs{hidenodeshells} = _flag($VARS->{hidenodeshells});
  $advanced_prefs{GPoptout} = _flag($VARS->{GPoptout});
  $advanced_prefs{defaultpostwriteup} = _flag($VARS->{defaultpostwriteup});
  $advanced_prefs{nonodeletcollapser} = _flag($VARS->{nonodeletcollapser});
  $advanced_prefs{HideNewWriteups} = _flag($VARS->{HideNewWriteups});
  $advanced_prefs{nullvote} = _flag($VARS->{nullvote});

  # Get notification preferences from settings JSON
  my %notification_prefs;
  if ($VARS->{settings}) {
    my $settings_json = eval { JSON::decode_json($VARS->{settings}) };
    if ($settings_json && $settings_json->{notifications}) {
      %notification_prefs = %{$settings_json->{notifications}};
    }
  }

  # Get nodelet order
  my $nodelet_order = $VARS->{nodelets} || '';
  my @nodelet_ids = split(/,/, $nodelet_order);

  my @nodelets;
  foreach my $node_id (@nodelet_ids) {
    $node_id =~ s/^\s+|\s+$//g;  # trim whitespace
    next unless $node_id =~ /^\d+$/;  # skip non-numeric

    my $nodelet = $DB->getNodeById($node_id);
    if ($nodelet) {
      # Use the loop variable (which we validated as numeric) to ensure integer type
      # The 0+ forces numeric context for JSON encoding
      push @nodelets, {
        node_id => 0 + $node_id,
        title => $nodelet->{title}
      };
    }
  }

  # Get available stylesheets for theme selection
  my $stylesheet_type = $DB->getType('stylesheet');
  my @available_stylesheets;
  my $current_stylesheet_title = '';

  if ($stylesheet_type) {
    # Get only "zen" stylesheets (exclude basesheet, print, etc.)
    # These are stylesheets that users can select as their theme
    my $csr = $DB->sqlSelectMany(
      'node_id, title',
      'node',
      "type_nodetype=" . $stylesheet_type->{node_id} . ' AND title NOT IN (' . join(',', map { $DB->quote($_) } Everything::Node::stylesheet->not_themes) . ')',
      'ORDER BY title'
    );

    while (my ($id, $title) = $csr->fetchrow_array) {
      push @available_stylesheets, {
        node_id => int($id),
        title => $title
      };

      # Check if this is the user's current stylesheet
      if ($VARS->{userstyle} && int($VARS->{userstyle}) == $id) {
        $current_stylesheet_title = $title;
      }
    }
  }

  # Get default stylesheet
  my $default_style_name = $Everything::CONF->default_style || 'Kernel Blue';
  my $default_style = $DB->getNode($default_style_name, 'stylesheet');
  my $default_style_id = $default_style ? $default_style->{node_id} : 0;

  # Get available nodelets for adding. Some only do anything for editors and admins; other
  # members aren't offered those, but one already in their saved list stays there (#4861).
  my %staff_nodelets = map { $_ => 1 } (
    Everything::Constants->NODELET_NEGLECTEDDRAFTS,
    Everything::Constants->NODELET_FORREVIEW,
    Everything::Constants->NODELET_MASTERCONTROL
  );
  my $is_staff = $user->is_editor || $user->is_admin;
  my $nodelet_type = $DB->getType('nodelet');
  my @available_nodelets;

  if ($nodelet_type) {
    my $csr = $DB->sqlSelectMany(
      'node_id, title',
      'node',
      'type_nodetype=' . $nodelet_type->{node_id},
      'ORDER BY title'
    );

    while (my ($id, $title) = $csr->fetchrow_array) {
      next if $staff_nodelets{$id} && !$is_staff;
      push @available_nodelets, {
        node_id => int($id),
        title => $title
      };
    }
  }

  # Get all notification types for configuration
  # Include description field and user-friendly descriptions for each notification
  my $notification_type = $DB->getType('notification');
  my @all_notifications;
  if ($notification_type) {
    my $csr = $DB->sqlSelectMany(
      'node.node_id, node.title, notification.description',
      'node JOIN notification ON node.node_id = notification.notification_id',
      'node.type_nodetype=' . $notification_type->{node_id},
      'ORDER BY node.title'
    );
    while (my ($id, $title, $description) = $csr->fetchrow_array) {
      # Clean up description - remove bracket links for display
      my $clean_desc = $description || '';
      $clean_desc =~ s/\[([^\]|]+)\|([^\]]+)\]/$2/g;  # [link|text] -> text
      $clean_desc =~ s/\[([^\]]+)\]/$1/g;             # [link] -> link

      push @all_notifications, {
        node_id => int($id),
        title => $title,
        description => $clean_desc,
        enabled => $notification_prefs{$id} ? 1 : 0
      };
    }
  }

  # Get blocked users using unified user interactions (both unfavorite + message blocking)
  my @blocked_users;

  # Get unfavorite users (writeup hiding)
  my %unfavorite_map;
  if($VARS->{unfavoriteusers})
  {
    my @unfavorites = split(/,/, $VARS->{unfavoriteusers});
    foreach my $uid (@unfavorites)
    {
      $uid =~ s/^\s+|\s+$//g;
      $unfavorite_map{$uid} = 1 if $uid =~ /^\d+$/;
    }
  }

  # Get message blocks
  my %message_block_map;
  my $csr = $DB->sqlSelectMany("ignore_node","messageignore","messageignore_id=".$user->node_id);
  while(my ($blocked_id) = $csr->fetchrow_array)
  {
    $message_block_map{$blocked_id} = 1;
  }

  # Combine both lists
  my %all_users = (%unfavorite_map, %message_block_map);

  foreach my $uid (keys %all_users)
  {
    my $blocked_user = $DB->getNodeById($uid);
    next unless $blocked_user;

    push @blocked_users, {
      node_id => int($blocked_user->{node_id}),
      title => $blocked_user->{title},
      type => $blocked_user->{type}{title},
      hide_writeups => $unfavorite_map{$uid} ? 1 : 0,
      block_messages => $message_block_map{$uid} ? 1 : 0
    };
  }

  # Get favorite users (using 'favorite' linktype)
  my @favorite_users;
  my $favorite_linktype = $DB->getNode('favorite', 'linktype');
  if ($favorite_linktype) {
    my $linktype_id = $favorite_linktype->{node_id};
    my $user_id = $user->node_id;

    my $fav_csr = $DB->sqlSelectMany(
      'to_node',
      'links',
      "from_node = $user_id AND linktype = $linktype_id"
    );

    while (my ($fav_id) = $fav_csr->fetchrow_array) {
      my $fav_user = $DB->getNodeById($fav_id);
      next unless $fav_user && $fav_user->{type}{title} eq 'user';

      push @favorite_users, {
        node_id => int($fav_user->{node_id}),
        title => $fav_user->{title}
      };
    }
  }

  # Get nodelet-specific settings for active nodelets
  my %nodelet_settings;
  foreach my $nodelet (@nodelets) {
    my $title = $nodelet->{title};

    # New Writeups nodelet settings
    if ($title eq 'New Writeups') {
      $nodelet_settings{$nodelet->{node_id}} = {
        num_newwus => int($VARS->{num_newwus} || 15),
        nw_nojunk => _flag($VARS->{nw_nojunk})
      };
    }
  }

  # Check if user is an editor (for showing Admin Settings tab)
  my $is_editor = $APP->isEditor($user->NODEDATA) ? 1 : 0;

  # Get profile data for Edit Profile tab
  my $user_node = $user->NODEDATA;
  my $user_vars = $user->VARS || {};

  # Check if user can have an image
  my $can_have_image = 0;
  my $users_with_image = $DB->getNode('users with image', 'nodegroup');
  if ($users_with_image && Everything::isApproved($user_node, $users_with_image)) {
    $can_have_image = 1;
  } elsif ($APP->getLevel($user_node) >= 1) {
    $can_have_image = 1;
  }

  # Get user bookmarks
  my @bookmarks;
  if ($user_vars->{bookmarks}) {
    my @bookmark_ids = split(/,/, $user_vars->{bookmarks});
    foreach my $bm_id (@bookmark_ids) {
      $bm_id =~ s/^\s+|\s+$//g;
      next unless $bm_id =~ /^\d+$/;
      my $bm_node = $DB->getNodeById($bm_id);
      if ($bm_node) {
        push @bookmarks, {
          node_id => int($bm_node->{node_id}),
          title => $bm_node->{title}
        };
      }
    }
  }

  my %profile_data = (
    node_id => int($user->node_id),
    title => $user->title,
    realname => $user_node->{realname} || '',
    email => $user_node->{email} || '',
    # A new address waiting for confirmation from that address (#4908)
    pending_email => ($APP->pending_email_change($user_node) || {})->{email} // '',
    doctext => $user_node->{doctext} || '',
    imgsrc => $user_node->{imgsrc} || '',
    imgsrc_url => $APP->homenode_image_url( $user_node->{imgsrc} ),
    mission => $user_vars->{mission} || '',
    specialties => $user_vars->{specialties} || '',
    employment => $user_vars->{employment} || '',
    motto => $user_vars->{motto} || '',
  );

  # Ensure nodelets have numeric node_ids for JSON encoding
  # (Perl stringifies scalars used as hash keys, which can affect JSON output)
  my @nodelets_json = map { { node_id => 0 + $_->{node_id}, title => $_->{title} } } @nodelets;

  my $response = {
    type => 'settings',
    settingsPreferences => \%settings_prefs,
    advancedPreferences => \%advanced_prefs,
    repThresholdDefault => int($Everything::CONF->writeuplowrepthreshold),
    nodelets => \@nodelets_json,
    availableNodelets => \@available_nodelets,
    notificationPreferences => \@all_notifications,
    blockedUsers => \@blocked_users,
    favoriteUsers => \@favorite_users,
    nodeletSettings => \%nodelet_settings,
    availableStylesheets => \@available_stylesheets,
    currentStylesheet => $current_stylesheet_title,
    defaultStylesheetId => $default_style_id,
    # currentUser identity (node_id/title) deduped (#4399): the viewer's own
    # identity is read from the global e2.user prop in React, not re-emitted here.
    # Profile tab data
    profileData => \%profile_data,
    canHaveImage => $can_have_image ? 1 : 0,
    bookmarks => \@bookmarks
  };

  # Add admin settings data for editors
  if ($is_editor) {
    # Editor-specific settings
    $response->{editorPreferences} = {
      hidenodenotes => _flag($VARS->{hidenodenotes})
    };

    # Macro definitions with defaults
    my %default_macros = (
      'room' => '/say /msg $1 Just so you know - you are not in the default room, where most people stay. To get back into the main room, either visit [go outside], or: go to the top of the "other users" nodelet, pick "outside" from the dropdown list, and press the "Go" button.',
      'newbie' => "/say /msg \$1 Hello, your writeups could use a little work. Read [Everything University] and [Everything FAQ] to improve your current and future writeups. \$2+\n/say /msg \$1 If you have any questions, you can send me a private message by typing this in the chatterbox: /msg \$0 (Your message here.)",
      'html' => '/say /msg $1 Your writeups could be improved by using some HTML tags, such as <p> , which starts a new paragraph. [Everything FAQ: Can I use HTML in my writeups?] lists the tags allowed here, and [E2 HTML tags] shows you how to use them.',
      'wukill' => '/say /msg $1 FYI - I removed your writeup $2+',
      'nv' => '/say /msg $1 Hey, I know that you probably didn\'t mean to, but advertising your writeups ("[nodevertising]") in the chatterbox isn\'t cool. Imagine if everyone did that - there would be no room for chatter.',
      'misc1' => "/say /msg \$0 Use this for your own custom macro. See [macro FAQ] for information about macros.\n/say /msg \$0 If you have an idea of another thing to add that would be wanted by many people, give N-Wing a /msg.",
      'misc2' => '/say /msg $0 Yup, this is an area for another custom macro.'
    );

    # Get user's current macros (or defaults if not defined)
    my @macros;
    foreach my $name (sort keys %default_macros) {
      my $var_key = 'chatmacro_' . $name;
      my $text = $VARS->{$var_key};
      my $enabled = defined $text && length($text) > 0 ? 1 : 0;

      # Use default if not defined
      $text = $default_macros{$name} unless $enabled;

      # Convert square brackets to curly for display (legacy workaround)
      $text =~ s/\[/{/g;
      $text =~ s/\]/}/g;

      push @macros, {
        name => $name,
        text => $text,
        enabled => $enabled
      };
    }

    $response->{macros} = \@macros;
    $response->{maxMacroLength} = 768;
  }

  return $response;
}

__PACKAGE__->meta->make_immutable;
1;
