use Object::Pad;

class Everything::API::cool :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;

# API endpoints for cool-related actions
# POST /api/cool/writeup/:id - Award C! to a writeup
# POST /api/cool/edcool/:id - Toggle editor cool (star) on any node (e2node, superdoc, etc)
# POST /api/cool/bookmark/:id - Toggle bookmark on any node (writeup, e2node, superdoc, etc)

sub routes
{
  return {
    "writeup/:id" => "award_cool(:id)",
    "edcool/:id" => "toggle_edcool(:id)",
    "edcool/:id/status" => "edcool_status(:id)",
    "bookmark/:id" => "toggle_bookmark(:id)",
    "bookmark/:id/status" => "bookmark_status(:id)"
  };
}

sub award_cool {
    my ( $self, $REQUEST, $writeup_id ) = @_;

    my $user = $REQUEST->user;

    # Check if user is logged in
    if ( $user->is_guest ) {
        return [$self->HTTP_OK, { success => 0, error => 'You must be logged in to award C!s' }];
    }

    # Check if user has C!s available
    my $cools_left = $user->coolsleft;
    unless ( $cools_left && $cools_left > 0 ) {
        return [$self->HTTP_OK, { success => 0, error => 'You have no C!s remaining' }];
    }

    # Validate inputs
    $writeup_id = int($writeup_id || 0);
    unless ($writeup_id) {
        return [$self->HTTP_OK, { success => 0, error => 'Missing writeup_id' }];
    }

    # Get writeup node
    my $writeup = $self->APP->node_by_id($writeup_id);
    unless ( $writeup && $writeup->type->title eq 'writeup' ) {
        return [$self->HTTP_OK, { success => 0, error => 'Writeup not found' }];
    }

    # Check if user is the author
    if ( $writeup->author_user == $user->node_id ) {
        return [$self->HTTP_OK, { success => 0, error => 'You cannot C! your own writeup' }];
    }

    # Check if user has already cooled this writeup
    my $existing_cool = $self->DB->sqlSelectHashref( '*', 'coolwriteups',
            'cooledby_user='
          . $user->node_id
          . ' AND coolwriteups_id='
          . $writeup_id );

    if ($existing_cool) {
        return [$self->HTTP_OK, { success => 0, error => 'You have already C!\'d this writeup' }];
    }

    # Award the C! - insert into coolwriteups table
    my $new_cools_left;
    my $success = eval {
        $self->DB->sqlInsert('coolwriteups', {
            coolwriteups_id => $writeup_id,
            cooledby_user => $user->node_id
        });

        # Sync the cached cool count from the coolwriteups table. Was a
        # `$cooled++` delta, but historical delta paths accumulated drift
        # (#4011 / cluster #4137). SUM-rebuild matches the reconciliation
        # job at jobs/job_reconcile_rep_and_cools.pl.
        my $WRITEUP = $writeup->NODEDATA;
        $WRITEUP->{cooled} = $self->DB->sqlSelect(
            'COUNT(*)', 'coolwriteups',
            "coolwriteups_id=$writeup_id"
        ) // 0;
        $self->DB->updateNode($WRITEUP, -1);

        # Decrement user's cools remaining and save immediately
        my $USER = $user->NODEDATA;
        my $VARS = $self->APP->getVars($USER);
        # cools can be stored as a blank/space string -> coerce to a number first
        # so the comparison + int below don't warn "isn't numeric" (#4307).
        my $cools = ($VARS->{cools} // '') =~ /^\s*(-?\d+)/ ? $1 : 0;
        $cools-- if $cools > 0;
        $VARS->{cools} = $cools;
        Everything::setVars($USER, $VARS);
        $new_cools_left = int($cools);

        # Grant experience to the writeup author
        $self->APP->adjustExp($writeup->author_user, 20);

        return 1;
    };

    unless ($success) {
        return [$self->HTTP_OK, { success => 0, error => 'Failed to award C!' }];
    }

    # Achievements: C!s given by the voter, and C!s and XP for the author
    $self->APP->check_achievements( $user->node_id, 'cool' );
    $self->APP->check_achievements( $writeup->author_user, 'cool', 'experience' );

    # Send Cool Man Eddie message to the writeup author. Two opt-out gates:
    #   1. The author's no_coolnotification user-var (per-author setting —
    #      "don't notify me when my writeups are cooled"). Lives here in the
    #      cool API because it's cool-specific, not a general message rule.
    #   2. message_forward_to / messageignore / etc., handled by
    #      sendPrivateMessage. The previous raw sqlInsert bypassed all of
    #      these and was the root of #4142 — cool notifications addressed to
    #      Decaversal Studios never reached Jet-Poop's forwarded inbox.
    my $eddie = $self->DB->getNode('Cool Man Eddie', 'user');
    my $parent = $writeup->parent;
    if ($eddie && $parent) {
        my $author_vars = $self->APP->getVars(
            $self->DB->getNodeById($writeup->author_user));
        unless ($author_vars && $author_vars->{no_coolnotification}) {
            $self->APP->sendPrivateMessage(
                $eddie,
                $writeup->author_user,
                'Hey, [' . $user->title . '[user]] just cooled [' . $parent->title . '], baby!',
            );
        }
    }

    return [$self->HTTP_OK, {
        success         => 1,
        message         => 'C! awarded successfully',
        writeup_id      => $writeup_id,
        cools_remaining => $new_cools_left
    }];
}

sub toggle_edcool
{
  my ($self, $REQUEST, $node_id) = @_;
  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Check if user is an editor
  unless ($user->is_editor) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Editor access required',
      message => 'Only editors can cool nodes'
    }];
  }

  # Get the node
  my $node = $APP->node_by_id($node_id);
  unless ($node) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Node not found',
      message => 'The specified node does not exist'
    }];
  }

  # Check if the node allows editor cooling
  my $NODE = $node->NODEDATA;
  unless ($APP->can_edcool($NODE)) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Cannot cool this node',
      message => 'This node cannot be editor cooled'
    }];
  }

  # Get coollink linktype
  my $coollink_type = $DB->getNode('coollink', 'linktype');
  unless ($coollink_type) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'System error',
      message => 'coollink linktype not found'
    }];
  }

  my $coollink_id = $coollink_type->{node_id};

  my $coolnodes = $DB->getNode('coolnodes', 'nodegroup');
  unless ($coolnodes) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'System error',
      message => 'coolnodes nodegroup not found'
    }];
  }

  # Check if node is already cooled
  my $existing_link = $DB->sqlSelectHashref('*', 'links',
    "from_node=$node_id AND linktype=$coollink_id");

  if ($existing_link) {
    unless ($self->_may_uncool($NODE, $existing_link, $user)) {
      my $cooler = $DB->getNodeById($existing_link->{to_node});
      return [$self->HTTP_OK, {
        success => 0,
        error => 'Only the editor who cooled this node can uncool it',
        message => 'Cooled by ' . ($cooler ? $cooler->{title} : 'another editor')
      }];
    }

    # Remove the cool, and take the node off Page of Cool
    $DB->sqlDelete('links',
      "from_node=$node_id AND linktype=$coollink_id");
    $DB->removeFromNodegroup($coolnodes, $NODE, -1);

    return [$self->HTTP_OK, {
      success => 1,
      action => 'uncooled',
      message => 'Editor cool removed',
      edcooled => 0
    }];
  } else {
    # The cool links the node to the editor who cooled it (Editor Endorsements,
    # "cooled by"), and the coolnodes group is what Page of Cool lists
    $DB->sqlInsert('links', {
      from_node => $node_id,
      to_node => $user->node_id,
      linktype => $coollink_id,
      hits => 0,
      food => 0
    });
    $DB->insertIntoNodegroup($coolnodes, -1, $NODE);

    $self->_tell_authors_of_edcool($NODE) if $NODE->{type}{title} eq 'e2node';

    return [$self->HTTP_OK, {
      success => 1,
      action => 'cooled',
      message => 'Editor cool added',
      edcooled => 1,
      can_uncool => 1,
      edcooled_by => {
        node_id => $user->node_id,
        title => $user->title
      }
    }];
  }
}

# Who may take an editor cool off: the editor who cooled it; anyone, if that
# person is no longer an editor; and anyone, on an e2node with no writeups.
sub _may_uncool
{
  my ($self, $NODE, $link, $user) = @_;
  return 1 if $link->{to_node} == $user->node_id;
  return 1 if $NODE->{type}{title} eq 'e2node' && !@{ $NODE->{group} || [] };
  my $cooler = $self->APP->node_by_id($link->{to_node});
  return $cooler && $cooler->is_editor ? 0 : 1;
}

# Cool Man Eddie tells everyone with a writeup in an editor-cooled e2node,
# unless they've turned off cool notifications.
sub _tell_authors_of_edcool
{
  my ($self, $NODE) = @_;
  my $DB = $self->DB;
  my $eddie = $DB->getNode('Cool Man Eddie', 'user') or return;

  my %seen;
  my @authors = grep { !$seen{$_}++ }
    map { my $wu = $DB->getNodeById($_); $wu ? $wu->{author_user} : () } @{ $NODE->{group} || [] };
  @authors = grep {
    my $vars = $self->APP->getVars($DB->getNodeById($_));
    !($vars && $vars->{no_coolnotification});
  } @authors;
  return unless @authors;

  $self->APP->sendPrivateMessage($eddie, \@authors,
    'Yo, the entire node [' . $NODE->{title} . '], in which you have a writeup, was editor cooled. '
    . "Your reward is knowing you're cooler than liquid nitrogen.");
  return;
}

sub toggle_bookmark
{
  my ($self, $REQUEST, $node_id) = @_;
  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  # Guests cannot bookmark
  if ($user->is_guest) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Login required',
      message => 'You must be logged in to bookmark'
    }];
  }

  # Resolve the effective bookmark target: a writeup itself isn't bookmarkable
  # (disable_bookmark), so a bookmark request from a writeup is redirected to its parent
  # e2node -- a display override so the bookmark control on a writeup page targets the
  # containing node. See _bookmark_target.
  my $node = $self->_bookmark_target($node_id);
  unless ($node) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Node not found',
      message => 'The specified node does not exist'
    }];
  }
  $node_id = $node->node_id;  # links rows + the CME notification follow the effective node

  # Check if node allows bookmarking
  my $NODE = $node->NODEDATA;
  unless ($APP->can_bookmark($NODE)) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Cannot bookmark',
      message => 'You cannot bookmark this node'
    }];
  }

  # Get bookmark linktype
  my $bookmark_type = $DB->getNode('bookmark', 'linktype');
  unless ($bookmark_type) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'System error',
      message => 'bookmark linktype not found'
    }];
  }

  my $bookmark_id = $bookmark_type->{node_id};
  my $user_id = $user->node_id;

  # Check if already bookmarked
  my $existing_link = $DB->sqlSelectHashref('*', 'links',
    "from_node=$user_id AND to_node=$node_id AND linktype=$bookmark_id");

  if ($existing_link) {
    # Remove the bookmark
    $DB->sqlDelete('links',
      "from_node=$user_id AND to_node=$node_id AND linktype=$bookmark_id");

    return [$self->HTTP_OK, {
      success => 1,
      action => 'unbookmarked',
      message => 'Bookmark removed',
      bookmarked => 0
    }];
  } else {
    # A member can bookmark what they can read; removing one never needs that check.
    unless ($APP->can_read_node_as($node, $user)) {
      return [$self->HTTP_OK, {
        success => 0,
        error => 'Node not found',
        message => 'The specified node does not exist'
      }];
    }

    # Add the bookmark
    $DB->sqlInsert('links', {
      from_node => $user_id,
      to_node => $node_id,
      linktype => $bookmark_id,
      hits => 0,
      food => 0
    });

    # Cool Man Eddie bookmark notification, at parity with the legacy bookmark opcode.
    $self->_notify_bookmark($node, $user);

    return [$self->HTTP_OK, {
      success => 1,
      action => 'bookmarked',
      message => 'Bookmark added',
      bookmarked => 1
    }];
  }
}

# Cool Man Eddie bookmark notification, ported from the legacy bookmark opcode (#4292):
#   * writeup -> notify its single author
#   * e2node  -> notify EVERY writeup author in the group ("the entire node ...")
# Opt-outs: the bookmarker's no_bookmarkinformer suppresses all; each recipient's
# no_bookmarknotification (and self-bookmarking) is skipped; recipients are de-duped.
# The message names the bookmarker unless they set anonymous_bookmark (#4732).
# The structured 'bookmark' notification is intentionally omitted in the API layer --
# addNotification requires htmlcode delegation that isn't available here, the same
# decision as Application.pm's nodenote path (Application.pm:1417).
# Resolve the node a bookmark should actually attach to. A writeup itself isn't bookmarkable
# (the writeup nodetype carries disable_bookmark), so a bookmark of a writeup is treated as a
# bookmark of its parent e2node -- a display override so the bookmark control on a writeup page
# targets the containing node. Any other (bookmarkable) node is returned unchanged. Returns the
# blessed effective node, or undef if $node_id doesn't resolve.
sub _bookmark_target
{
  my ($self, $node_id) = @_;
  my $APP = $self->APP;

  my $node = $APP->node_by_id($node_id) or return;
  if ($node->type->title eq 'writeup') {
    my $parent_id = $node->NODEDATA->{parent_e2node};
    my $parent = $parent_id ? $APP->node_by_id($parent_id) : undef;
    $node = $parent if $parent;
  }
  return $node;
}

sub _notify_bookmark
{
  my ($self, $node, $user) = @_;
  my $APP = $self->APP;
  my $DB  = $self->DB;

  return if $user->VARS->{no_bookmarkinformer};          # bookmarker opted out of informing

  my $type = $node->type->title;
  return unless $type eq 'writeup' || $type eq 'e2node'; # only these get a CME message

  my $eddie = $DB->getNode('Cool Man Eddie', 'user');
  return unless $eddie;

  my $NODE    = $node->NODEDATA;
  my $title   = $node->title;
  my $user_id = $user->node_id;
  my @group   = @{ $NODE->{group} || [] };

  my (@recipients, %seen, $eddiemessage);

  if (@group) {
    # e2node with writeups: every author who hasn't opted out (and isn't the bookmarker)
    foreach my $wu_id (@group) {
      my $wu = $APP->node_by_id($wu_id) or next;
      my $author_id = $wu->author_user or next;
      next if $author_id == $user_id;
      next if $seen{$author_id}++;
      my $author = $APP->node_by_id($author_id) or next;
      next if $author->VARS->{no_bookmarknotification};
      push @recipients, $author_id;
    }
    return unless @recipients;
    $eddiemessage = "the entire node [$title], in which you have a writeup,";
  } else {
    # writeup, or a group-less e2node nodeshell: the single author
    my $author_id = $NODE->{createdby_user} || $NODE->{author_user};
    return unless $author_id;
    return if $author_id == $user_id;
    my $author = $APP->node_by_id($author_id) or return;
    return if $author->VARS->{no_bookmarknotification};
    push @recipients, $author_id;
    $eddiemessage = $type eq 'writeup' ? "your writeup [$title]" : "your nodeshell [$title]";
  }

  # Name the bookmarker (the opcode sent the message "via" them until #4292) unless they
  # asked to bookmark anonymously; an author who ignores the bookmarker gets the unnamed one.
  my $anonymous = $user->VARS->{anonymous_bookmark};
  my $by = ' by [' . $user->title . '[user]]';
  my (@named, @unnamed);
  foreach my $author_id (@recipients) {
    my $author = $APP->node_by_id($author_id);
    if ($anonymous || ($author && $author->is_ignoring_messages($user_id))) {
      push @unnamed, $author_id;
    } else {
      push @named, $author_id;
    }
  }
  $APP->sendPrivateMessage($eddie, \@named, "Yo, $eddiemessage was bookmarked$by. Dig it, baby.") if @named;
  $APP->sendPrivateMessage($eddie, \@unnamed, "Yo, $eddiemessage was bookmarked. Dig it, baby.") if @unnamed;
  return;
}

sub edcool_status
{
  my ($self, $REQUEST, $node_id) = @_;
  my $user = $REQUEST->user;
  my $DB = $self->DB;

  # Editors only
  unless ($user->is_editor) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Editor access required'
    }];
  }

  # Get coollink linktype
  my $coollink_type = $DB->getNode('coollink', 'linktype');
  unless ($coollink_type) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'System error'
    }];
  }

  my $coollink_id = $coollink_type->{node_id};

  # Check if node is editor cooled
  my $existing_link = $DB->sqlSelectHashref('to_node', 'links',
    'from_node=' . int($node_id) . " AND linktype=$coollink_id LIMIT 1");
  return [$self->HTTP_OK, { success => 1, edcooled => 0 }] unless $existing_link;

  my $node = $DB->getNodeById(int($node_id));
  my $cooler = $DB->getNodeById($existing_link->{to_node});
  return [$self->HTTP_OK, {
    success => 1,
    edcooled => 1,
    can_uncool => ($node && $self->_may_uncool($node, $existing_link, $user)) ? 1 : 0,
    ($cooler && $cooler->{type}{title} eq 'user'
      ? (edcooled_by => { node_id => int($cooler->{node_id}), title => $cooler->{title} }) : ()),
  }];
}

sub bookmark_status
{
  my ($self, $REQUEST, $node_id) = @_;
  my $user = $REQUEST->user;
  my $DB = $self->DB;

  # Guests cannot bookmark
  if ($user->is_guest) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'Login required'
    }];
  }

  # Get bookmark linktype
  my $bookmark_type = $DB->getNode('bookmark', 'linktype');
  unless ($bookmark_type) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'System error'
    }];
  }

  my $bookmark_id = $bookmark_type->{node_id};
  my $user_id = $user->node_id;

  # Mirror toggle_bookmark: on a writeup, the bookmark lives on its parent e2node, so the
  # displayed bookmarked-state must be read from that same effective target.
  my $target = $self->_bookmark_target($node_id);
  $node_id = $target->node_id if $target;

  # Check if bookmarked
  my $existing_link = $DB->sqlSelectHashref('*', 'links',
    "from_node=$user_id AND to_node=$node_id AND linktype=$bookmark_id");

  return [$self->HTTP_OK, {
    success => 1,
    bookmarked => $existing_link ? 1 : 0
  }];
}

# Spends from the member's own balances: one at a time, from fresh values
guard one_at_a_time => qw(award_cool);

1;
