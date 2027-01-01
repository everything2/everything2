use Object::Pad;

class Everything::Node::writeup :isa(Everything::Node::document);

use Everything::Achievements;
use Everything::DataStash::newwriteups;
use Everything::Dates;
use Everything::Links;
use Everything::Node::notification ();
use Everything::Search;
use Everything::SecurityLog qw(:events);
use Everything::Settings;

sub json_display
{
  my ($self, $user) = @_;
  my $writeup = $self->single_writeup_display($user);
  # A draft (which inherits this) usually has no parent e2node yet, nor does an orphaned writeup.
  return $writeup if UNIVERSAL::isa($self->parent, "Everything::Node::null");
  my $softlinks = $self->parent->softlinks($user);
  if(scalar(@$softlinks))
  {
    $writeup->{softlinks} = $softlinks;
  }

  return $writeup;
}

# $cools is cools_of() for all the writeups that are shown together
sub single_writeup_display
{
  my ($self, $user, $cools) = @_;

  my $values = $self->SUPER::json_display;

  $cools //= $self->cools_of($self->node_id);
  $values->{cools} = $cools->{$self->node_id} if $cools->{$self->node_id};

  $values->{writeuptype} = $self->writeuptype;

  # Add publishtime for writeups (preferred over createtime for display)
  if($self->publishtime)
  {
    $values->{publishtime} = Everything::Dates->iso($self->publishtime);
  }

  # Add author lasttime data for logged-in users
  # Used for "time since author was here" display
  my $author = $self->author;
  if($author && !UNIVERSAL::isa($author, "Everything::Node::null"))
  {
    my $author_vars = $author->VARS || {};

    # Add lasttime (as ISO date)
    if($author->lasttime && $author->shows_lasttime_to($user))
    {
      $values->{author}{lasttime} = Everything::Dates->iso($author->lasttime);
    }

    # Add hidelastseen flag so React can respect author's privacy setting
    $values->{author}{hidelastseen} = int($author_vars->{hidelastseen} || 0);

    # Mark if author is a bot (Webster 1913)
    $values->{author}{is_bot} = ($author->title eq 'Webster 1913') ? 1 : 0;
  }

  my $parent = $self->parent;
  if($parent && !UNIVERSAL::isa($parent, "Everything::Node::null"))
  {
    $values->{parent} = $parent->json_reference;
    # Add writeup count from parent's group
    my $parent_group = $parent->group || [];
    $values->{parent}{writeup_count} = scalar(@$parent_group);
  }

  return $values if $user->is_guest;

  my $vote = $self->user_has_voted($user);

  # Webster definitions and prevent_vote writeups show no vote buttons
  if($self->author_user != $user->node_id && !$self->takes_votes)
  {
    $values->{unvotable} = 1;
  }

  # Whether it's hidden from New Writeups, for those who can change that
  if($self->author_user == $user->node_id || $user->is_editor)
  {
    $values->{notnew} = $self->notnew;
  }

  if($vote || $self->author_user == $user->node_id)
  {
    foreach my $key ("reputation","upvotes","downvotes")
    {
      $values->{$key} = int($self->$key);
    }
  }

  if($vote)
  {
    $values->{vote} = $vote->{weight};
  }

  # Add insured status for editors
  if($user->is_editor)
  {
    my $insured_status = $self->DB->getNode('insured', 'publication_status');
    if($insured_status)
    {
      my $current_status = $self->DB->sqlSelect('publication_status', 'draft', "draft_id=" . $self->node_id);
      $values->{insured} = ($current_status && $current_status == $insured_status->{node_id}) ? 1 : 0;

      # If insured, get publisher info
      if($values->{insured})
      {
        my $publisher_id = $self->DB->sqlSelect('publisher', 'publish', "publish_id=" . $self->node_id);
        if($publisher_id)
        {
          my $publisher = $self->APP->node_by_id($publisher_id);
          if($publisher && $publisher->type->title eq 'user')
          {
            $values->{insured_by} = {
              node_id => $publisher->node_id,
              title => $publisher->title
            };
          }
        }
      }
    }

    # Check if the parent e2node has an editor cool
    if($parent && !UNIVERSAL::isa($parent, "Everything::Node::null"))
    {
      my $coollink_type = $self->DB->getNode('coollink', 'linktype');
      if($coollink_type)
      {
        my $edcool_link = $self->DB->sqlSelectHashref('to_node', 'links',
          'from_node=' . $parent->node_id . ' AND linktype=' . $coollink_type->{node_id} . ' LIMIT 1');
        $values->{edcooled} = $edcool_link ? 1 : 0;
      }
    }
  }

  # Check if user has bookmarked this writeup
  if(!$user->is_guest)
  {
    my $bookmark_type = $self->DB->getNode('bookmark', 'linktype');
    if($bookmark_type)
    {
      my $bookmark_link = $self->DB->sqlSelectHashref('*', 'links',
        'from_node=' . $user->node_id . ' AND to_node=' . $self->node_id . ' AND linktype=' . $bookmark_type->{node_id});
      $values->{bookmarked} = $bookmark_link ? 1 : 0;
    }

    # Add social sharing information if user hasn't disabled it
    my $user_vars = $user->VARS;
    unless($user_vars->{nosocialbookmarking})
    {
      # Generate short URL for social sharing
      my $short_url = Everything::Links->short($self->node_id);
      my $share_title = $self->title;
      if($parent && !UNIVERSAL::isa($parent, "Everything::Node::null"))
      {
        $share_title = $parent->title;
      }
      $values->{social_share} = {
        short_url => $short_url,
        title => $share_title
      };
    }
  }

  return $values;
}

# Who C!ed each of these writeups, the first of them first: { writeup id => [short form of the user, ...] }
sub cools_of
{
  my ($class, @ids) = @_;
  return {} unless @ids;
  my %cools;
  foreach my $row (@{ $class->DB->{dbh}->selectall_arrayref('SELECT coolwriteups_id, node_id, title FROM coolwriteups
    JOIN node ON node_id = cooledby_user WHERE coolwriteups_id IN (' . join(',', map { int } @ids) . ') ORDER BY tstamp') || [] })
  {
    push @{ $cools{$row->[0]} }, { node_id => int($row->[1]), title => $row->[2], type => 'user' };
  }
  return \%cools;
}

sub user_has_voted
{
  my ($self,$user) = @_;

  my $record = $self->DB->sqlSelectHashref("*","vote","voter_user=".$user->node_id." and vote_id=".$self->node_id);
  return $record || undef;
}

sub reputation
{
  my ($self) = @_;
  return $self->NODEDATA->{reputation};
}

sub downvotes
{
  my ($self) = @_;
  return $self->vote_count(-1);
}

sub upvotes
{
  my ($self) = @_;
  return $self->vote_count(1);
}

sub vote_count
{
  my ($self, $direction) = @_;
  return $self->DB->sqlSelect("count(*)","vote","vote_id=".$self->node_id." and weight=$direction");
}

sub path
{
  my ($self) = @_;
  my $author = $self->author;
  return Everything::Links->path(type => $self->NODEDATA->{type}{title}, title => $self->title, node_id => $self->node_id,
    author => $author->is_null ? undef : $author->title);
}

# The way to its e2node, saying how many others are there, and that e2node's firmlinks
sub page_header
{
  my ($self) = @_;
  my $parent = $self->parent;
  return {} if $parent->is_null;
  return {
    parentLink => { node_id => $parent->node_id, title => $parent->title, otherWriteupCount => @{$parent->NODEDATA->{group} || []} - 1 },
    $parent->isa('Everything::Node::e2node') ? $parent->header_firmlinks : (),
  };
}

sub parent
{
  my ($self) = @_;

  return $self->APP->node_by_id($self->NODEDATA->{parent_e2node}) || Everything::Node::null->new;
}

sub writeuptype
{
  my ($self) = @_;

  if(defined($self->NODEDATA->{wrtype_writeuptype}))
  {
    if(my $writeuptype = $self->APP->node_by_id($self->NODEDATA->{wrtype_writeuptype}))
    {
      return $writeuptype->title;
    }
  }
  return;
}

sub publishtime
{
  my ($self) = @_;
  return $self->NODEDATA->{publishtime};
}

# May anyone vote on it? Not if it's a Webster 1913 definition, or it or its e2node is marked prevent_vote.
sub takes_votes
{
  my ($self) = @_;
  return 0 if ($self->writeuptype // '') eq 'definition';
  return (grep { $_->parameter('prevent_vote') } grep { $_ } $self, $self->e2node) ? 0 : 1;
}

# Record somebody's vote on it, 1 or -1, or change the one they have. A new one uses up one of their votes,
# and may earn them a GP. Its author gains 1 XP for an upvote, and loses it again if the vote is changed.
# Whether they may vote on it is for the caller to have checked. Returns whether the vote was saved.
sub record_vote
{
  my ($self, $voter, $weight) = @_;
  my ($DB, $id, $voter_id) = ($self->DB, int($self->node_id), int($voter->node_id));

  my $had = $self->user_has_voted($voter);
  if ($had)
  {
    # It keeps its first votetime and records when it changed: the reputation graph orders by the later
    return 0 unless $DB->sqlUpdate('vote', { weight => $weight, -revotetime => 'NOW()' }, "voter_user=$voter_id AND vote_id=$id");
  }
  else
  {
    return 0 unless $DB->sqlInsert('vote', { vote_id => $id, voter_user => $voter_id, weight => $weight, -votetime => 'NOW()' });
    $voter->add_votes(-1);
  }
  $self->recount_votes;

  my $was_up = $had && $had->{weight} > 0;
  $self->_give_author_xp($weight > 0 ? 1 : -1) if $weight > 0 ? !$was_up : $was_up;
  $voter->add_gp(1) if !$had && rand(1.0) < $self->vote_gp_chance;
  return 1;
}

# Take a vote back, with the XP its author had from it. The voter can use it again, and keeps any GP it
# earned. Returns false if there was no vote.
sub remove_vote
{
  my ($self, $voter) = @_;
  my $had = $self->user_has_voted($voter) or return 0;
  return 0 unless int($self->DB->sqlDelete('vote', 'voter_user=' . int($voter->node_id) . ' AND vote_id=' . int($self->node_id)) || 0);

  $voter->add_votes(1);
  $self->recount_votes;
  $self->_give_author_xp(-1) if $had->{weight} > 0;
  return 1;
}

# How likely a new vote is to earn the voter a GP, from 0 to 1
sub vote_gp_chance
{
  return Everything::Settings->named('vote settings')->{voterExpChance} || 0;
}

# C! it: that uses up one of theirs, and earns its author 20 XP. Whether they may is for the caller to have
# checked. Returns whether it was saved.
sub add_cool
{
  my ($self, $user) = @_;
  return 0 unless $self->DB->sqlInsert('coolwriteups', { coolwriteups_id => $self->node_id, cooledby_user => $user->node_id });
  $self->recount_cools;
  $user->add_cools(-1);
  $self->_give_author_xp(20);
  return 1;
}

# Take a C! back, for them to use again. Its author keeps the XP.
sub remove_cool
{
  my ($self, $user) = @_;
  return 0 unless int($self->DB->sqlDelete('coolwriteups',
    'cooledby_user=' . int($user->node_id) . ' AND coolwriteups_id=' . int($self->node_id)) || 0);
  $self->recount_cools;
  $user->add_cools(1);
  return 1;
}

# Its stored totals are counted afresh each time: adding to them let them drift (#4137).
# jobs/job_reconcile_rep_and_cools.pl does the same.
sub recount_votes
{
  my ($self) = @_;
  my ($reputation, $total) = $self->DB->sqlSelect('COALESCE(SUM(weight),0), COUNT(*)', 'vote', 'vote_id=' . int($self->node_id));
  return defined $total ? $self->_save_totals({ reputation => $reputation, totalvotes => $total }) : 0;
}

sub recount_cools
{
  my ($self) = @_;
  my ($cools) = $self->DB->sqlSelect('COUNT(*)', 'coolwriteups', 'coolwriteups_id=' . int($self->node_id));
  return defined $cools ? $self->_save_totals({ cooled => $cools }) : 0;
}

# Saved through a fresh copy, so updateNode has only these to write
sub _save_totals
{
  my ($self, $totals) = @_;
  my $fresh = $self->DB->getNodeById($self->node_id, 'force') or return 0;
  foreach my $row ($self->NODEDATA, $fresh) { @$row{keys %$totals} = values %$totals }
  return $self->DB->updateNode($fresh, -1);
}

sub _give_author_xp
{
  my ($self, $xp) = @_;
  my $author = $self->APP->node_by_id($self->author_user);
  $author->add_xp($xp) if $author && $author->type->title eq 'user' && !$author->is_guest;
  return;
}

# An insured writeup has its draft row marked: an editor can't take down someone else's
sub is_insured
{
  my ($self) = @_;
  my $insured = $self->APP->node_by_name('insured', 'publication_status') or return 0;
  my ($status) = $self->DB->sqlSelect('publication_status', 'draft', 'draft_id=' . int($self->node_id));
  return ($status || 0) == $insured->node_id ? 1 : 0;
}

# Insure it or stop insuring it. The publish table is the insurance ledger, with the editor who did it.
sub set_insured
{
  my ($self, $user, $insured) = @_;
  my ($DB, $id) = ($self->DB, int($self->node_id));

  # Through updateNode, so that every worker sees it, but without the update hook, which has nothing to do.
  # A few writeups from December 2025 have no draft row to keep it in.
  $DB->sqlInsert('draft', { draft_id => $id, publication_status => 0 }) unless $DB->sqlSelect('draft_id', 'draft', "draft_id=$id");
  my $row = $DB->getNodeById($id, 'force');
  $row->{publication_status} = $insured ? $DB->getNode('insured', 'publication_status')->{node_id} : 0;
  $DB->updateNode($row, -1, undef, 1);

  $DB->sqlDelete('publish', "publish_id=$id");
  $DB->sqlInsert('publish', { publish_id => $id, publisher => $user->node_id }) if $insured;

  my $e2node = $self->e2node;
  $e2node->add_note($insured ? 'Insured' : 'Uninsured', $user) if $e2node;
  my $author = $self->APP->node_by_id($self->author_user);
  Everything::SecurityLog->record(SECLOG_WRITEUP_INSURANCE, $user, $user->title . ($insured ? ' insured' : ' uninsured')
    . ' "' . $self->title . '" by ' . ($author ? $author->title : 'unknown'), $self);
  return;
}

sub notnew
{
  my ($self) = @_;
  return int($self->NODEDATA->{notnew} || 0);
}

# The start of the writeup
sub metadescription
{
  my ($self) = @_;
  my $text = $self->excerpt($self->plain_text($self->doctext));
  return length($text) ? $text : $self->SUPER::metadescription;
}

sub is_junk
{
  my ($self) = @_;

  return ($self->reputation < $self->CONF->writeuplowrepthreshold) || 0;
}

sub is_log
{
  my ($self) = @_;

  return ($self->title =~ /^((January|February|March|April|May|June|July|August|September|October|November|December) [[:digit:]]{1,2}, [[:digit:]]{4})|(dream|editor|root) Log: /i) || 0;
}

# Tell those who'd want to know that it's been published: members who follow its author, and editors
# if the author is new. Then see what the author has achieved by it.
sub announce
{
  my ($self) = @_;
  my ($DB, $APP, $author) = ($self->DB, $self->APP, $self->author);

  my ($id, $author_id) = ($self->node_id, $author->node_id);
  my $followed = $APP->node_by_name('favorite', 'notification');
  my $following = $APP->node_by_name('favorite', 'linktype');
  if ($followed && $following)
  {
    my $followers = $DB->{dbh}->selectcol_arrayref('SELECT from_node FROM links WHERE to_node=? AND linktype=?',
      undef, $author_id, $following->node_id);
    foreach my $follower_id (@{$followers || []})
    {
      my $follower = $APP->node_by_id($follower_id) or next;
      next unless $follower->wants_notification($followed->node_id);
      $followed->send_to($follower_id, { node_id => $id, favorite_author => $author_id });
    }
  }

  Everything::Node::notification->announce('newbiewriteup', {
    node_id      => $id,
    author       => $author->title,
    writeup_id   => $id,
    author_id    => $author_id,
    publish_time => $self->publishtime,
  }) if $self->_author_is_new;

  Everything::Achievements->check($author_id, 'writeup', 'experience');
  return;
}

# Take it out of its e2node and back to drafts: its author's own, to carry on with, or by an editor,
# marked as removed and attached to the e2node so that it can be put back there. Who may do that to which
# writeups is for the caller to have checked. Returns whether it worked; if not, nothing has changed.
sub remove
{
  my ($self, $user, $reason) = @_;
  my $e2node = $self->e2node;
  my $is_author = $self->author_user == $user->node_id;
  my $is_editor = $user->is_editor;
  my $title = $self->title;

  $self->_become_draft($is_author ? { status => 'private' } : { status => 'removed', attach => 1 }) or return 0;

  $self->_try('note', sub { $e2node->add_note(
    $is_author && !$is_editor ? 'Returned to drafts by author' : $reason ? "Removed: $reason" : 'Returned to drafts',
    $user) }) if $e2node;
  $self->_recount_authors($user);
  $self->_take_back_xp($e2node);
  $self->_tell_of_removal($user, $e2node ? $e2node->title : $title, $reason);

  my $author = $self->APP->node_by_id($self->author_user);
  Everything::SecurityLog->record(SECLOG_NODE_REMOVE, $user, $user->title . ($is_author && !$is_editor
    ? " returned \"$title\" to drafts"
    : " removed \"$title\" by " . ($author ? $author->title : 'unknown') . ($reason ? ": $reason" : '')), $self);
  return 1;
}

# Its author's drafts with the same title get another one, and the e2node is shown afresh
sub on_save
{
  my ($self) = @_;
  my ($DB, $row) = ($self->DB, $self->NODEDATA);
  my $e2node = $DB->getNodeById($row->{parent_e2node}) or return;

  # Saving a draft sees to its title. There should be one at most.
  $DB->updateNode($_, -1) foreach $DB->getNodeWhere({ title => $e2node->{title}, author_user => $row->{author_user} }, 'draft');
  $DB->getCache->incrementGlobalVersion($e2node);
  return;
}

# Only gods can delete one. It's turned into a draft first, and that's what is deleted.
sub on_delete
{
  my ($self, $user) = @_;
  $self->unpublish($user, '(nuked)') if $user;
  return;
}

# Take it down because it, or its e2node, is going: it was blanked, or is being deleted. It becomes a
# removed draft with the e2node's plain title. Only for its author or an editor. Returns whether it did.
sub unpublish
{
  my ($self, $user, $reason) = @_;
  return 0 unless $self->type->title eq 'writeup';
  return 0 unless $self->author_user == $user->node_id || $user->is_editor;

  my $e2node = $self->e2node;
  my $title = $e2node ? $e2node->title : $self->title;
  $title =~ s/ \(\w+\)$// if !$e2node && $title =~ / \((\w+)\)$/ && $self->DB->getNode($1, 'writeuptype');

  $self->_become_draft({ status => 'removed', title => $title }) or return 0;

  $self->_tell_of_removal($user, $title, $reason);
  my $why = $reason ? ": $reason" : '';
  $self->add_note('Removed by ' . ($self->author_user == $user->node_id ? 'author' : '[' . $user->title . '[user]]') . $why);

  my $author = $self->APP->node_by_id($self->author_user);
  Everything::SecurityLog->record(SECLOG_MASSACRE, $user,
    "[$title] by [" . ($author ? $author->title : 'unknown') . "] was removed$why", $self);

  $self->_recount_authors($user);
  $self->_take_back_xp($e2node);
  return 1;
}

# It keeps its text, votes and C!s, and stops being a writeup in any other way. $how has the draft's status,
# its title if that changes, and whether to attach it to the e2node. All of it happens or none of it does.
sub _become_draft
{
  my ($self, $how) = @_;
  my ($DB, $id, $row, $e2node) = ($self->DB, int($self->node_id), $self->NODEDATA, $self->e2node);
  my $type = $DB->getType('draft') or return 0;
  my $status = $DB->getId($DB->getNode($how->{status}, 'publication_status')) or return 0;
  my $title = $how->{title} // $self->title;
  my $category = int($DB->getId($DB->getNode('category', 'linktype')) || 0);

  my $done = $DB->transactionWrap(sub {
    $DB->sqlUpdate('node', { type_nodetype => $type->{node_id}, title => $title }, "node_id=$id");
    $DB->sqlInsert('draft', { draft_id => $id, publication_status => $status }, { publication_status => $status });
    $DB->sqlDelete('writeup', "writeup_id=$id");
    $DB->sqlDelete('newwriteup', "node_id=$id");
    $DB->sqlDelete('publish', "publish_id=$id");
    $DB->sqlDelete('links', "to_node=$id OR (from_node=$id AND linktype=$category)");
    $DB->removeFromNodegroup($e2node->NODEDATA, $row, -1) if $e2node;
  }, 3);
  unless ($done)
  {
    # This worker's copy of the e2node may have lost it
    $DB->getNodeById($e2node->node_id, 'force') if $e2node;
    return 0;
  }

  Everything::Search->add_title($id, $title);

  # Whoever has this row goes on with it: nukeNode deletes what it has become
  @$row{qw(type type_nodetype title publication_status)} = ($type, $type->{node_id}, $title, $status);
  delete $row->{wrtype_writeuptype};
  $DB->getCache->incrementGlobalVersion($row);
  $DB->getCache->removeNode($row);

  Everything::Node::draft->new($row)->attach_to($e2node->node_id) if $e2node && $how->{attach};
  $self->refresh_new_writeups;
  return 1;
}

# How many its author has, now that it has become a writeup or stopped being one. $user is whoever did that: when
# it's their own, theirs is the object with the settings this request may save again.
sub _recount_authors
{
  my ($self, $user) = @_;
  my $author = $self->author_user == $user->node_id ? $user : $self->APP->node_by_id($self->author_user);
  $self->_try('writeup count', sub { $author->recount_writeups }) if $author && $author->isa('Everything::Node::user') && !$author->is_guest;
  return;
}

# The 5 XP its author had for publishing it, which nobody gets for one in a maintenance node
sub _take_back_xp
{
  my ($self, $e2node) = @_;
  $self->_give_author_xp(-5) unless $e2node && $e2node->is_maintenance;
  return;
}

# For the members who follow removals
sub _tell_of_removal
{
  my ($self, $user, $title, $reason) = @_;
  my $is_author = $self->author_user == $user->node_id;
  Everything::Node::notification->announce(($is_author ? 'author' : 'editor') . ' removed writeup', {
    writeup_id => int($self->node_id),
    title      => $title,
    author_id  => int($self->author_user),
    reason     => $reason,
    $is_author ? () : (editor_id => int($user->node_id)),
  });
  return;
}

# The e2node it's in, or undef if that's gone
sub e2node
{
  my ($self) = @_;
  my $e2node = $self->parent;
  return $e2node->isa('Everything::Node::null') ? undef : $e2node;
}

# List what's new now, instead of within the minute
sub refresh_new_writeups
{
  return Everything::DataStash::newwriteups->new->generate;
}

# It has happened by now, so if one of the things that follow goes wrong that's logged and the rest go on
sub _try
{
  my ($self, $what, $code) = @_;
  eval { $code->(); 1 } or $self->devLog($self->type->title . ' ' . $self->node_id . ", $what: $@");
  return;
}

# Its e2node's notes are shown with its own
sub _editor_notes_sql
{
  my ($self) = @_;
  return $self->SUPER::_editor_notes_sql($self->NODEDATA->{parent_e2node} || ());
}

# Is it their first writeup (those in maintenance nodes aside), or did they join in the last two weeks?
sub _author_is_new
{
  my ($self) = @_;
  my $author_id = int($self->author_user);

  my $where = "author_user=$author_id AND type_nodetype=" . $self->DB->getType('writeup')->{node_id};
  my $author = $self->APP->node_by_id($author_id);
  my $maintenance = $author ? $author->maintenance_writeups : [];
  $where .= ' AND node_id NOT IN (' . join(', ', @$maintenance) . ')' if @$maintenance;
  return 1 if $self->DB->sqlSelect('count(*)', 'node', $where) == 1;

  my $days = $self->DB->sqlSelect('TIMESTAMPDIFF(DAY, createtime, NOW())', 'node', "node_id=$author_id");
  return defined $days && $days >= 0 && $days < 14 ? 1 : 0;
}

sub field_whitelist
{
  return ["doctext","parent_e2node","wrtype_writeuptype","notnew"];
}

sub new_writeups_reference
{
  my ($self) = @_;

  my $outdata = {};

  foreach my $key (qw|author parent|)
  {
    my $node = $self->$key;
    $outdata->{$key} = $node->json_reference unless UNIVERSAL::isa($node, "Everything::Node::null");
  }

  foreach my $key (qw|title notnew node_id is_junk is_log writeuptype|)
  {
    $outdata->{$key} = $self->$key;
  }

  return $outdata;
}

sub insert {
 my ($self, $user, $data) = @_;

 my $newnode = $self->SUPER::insert($user, $data);

 # TODO: better superuser insert
 my $root = $self->APP->node_by_name("root","user");
 my $parent = $newnode->parent;
 $parent->group_add([$newnode->node_id], $root);
 $parent->update($root);

 return $newnode;
}

1;
