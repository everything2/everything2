use Object::Pad;

class Everything::Node::e2node :isa(Everything::Node) :does(Everything::Node::helper::group);

use List::Util qw(shuffle);
use Everything::SecurityLog qw(SECLOG_WRITEUP_REORDER);

field $firmlinks;    # once they're read

# Its writeups. Old groups can hold other things too.
sub _shows_member
{
  my ($self, $member) = @_;
  return $member->type->title eq 'writeup';
}

sub json_display
{
  my ($self, $user) = @_;
  my $values = $self->SUPER::json_display($user);

  my $group = [];
  my $createdby = $self->APP->node_by_id($self->createdby_user || 0);
  if($createdby)
  {
    $values->{createdby} = $createdby->json_reference;
  }

  # Check if node is locked (prevents new writeups)
  my $lock = $self->nodelock;
  if ($lock) {
    $values->{locked} = 1;
    $values->{lock_reason} = $lock->{nodelock_reason};
    $values->{lock_user_id} = $lock->{nodelock_user};
    # Resolve lock user to title for display
    my $lock_user = $self->APP->node_by_id($lock->{nodelock_user});
    $values->{lock_user_title} = $lock_user ? $lock_user->title : undef;
  } else {
    $values->{locked} = 0;
  }

  $values->{maintenance} = 1 if $self->is_maintenance;

  # Include orderlock_user so editors can see if writeup ordering is locked
  $values->{orderlock_user} = $self->NODEDATA->{orderlock_user} || 0;

  # Writeups the viewer's own settings hide aren't sent at all, only counted
  # ("2 writeups hidden"); GET /api/e2node/:id/writeups fetches them on "show".
  my $hidden_count;
  ($group, $hidden_count) = $self->writeup_group_display($user);
  $values->{hidden_count} = $hidden_count if $hidden_count;

  if(scalar(@$group) > 0)
  {
    $values->{group} = $group;
  }

  my $softlinks = $self->softlinks($user);

  if(scalar(@$softlinks) > 0)
  {
    $values->{softlinks} = $softlinks;
  }

  my $firmlinks = $self->firmlinks();
  $values->{firmlinks} = $firmlinks if @$firmlinks;

  return $values;
}

# ([writeup displays], number left out) for this viewer. Hidden writeups are left
# out unless $include_hidden; the count never says which rule hid them.
sub writeup_group_display
{
  my ($self, $user, $include_hidden) = @_;

  my $rules = $include_hidden ? undef : $self->writeup_hide_rules($user);
  my @all = @{$self->group || []};
  my @shown = grep { !$rules || !$self->writeup_is_hidden($_, $user, $rules) } @all;
  my $cools = Everything::Node::writeup->cools_of(map { $_->node_id } @shown);
  return ([ map { $_->single_writeup_display($user, $cools) } @shown ], @all - @shown);
}

# Which writeups the viewer has asked not to see on e2node pages: authors in their
# Pit of Abomination (unfavoriteusers), and writeups at or below their reputation
# threshold. repThreshold unset = the site default (guests too); 'none' = never hide;
# blank = 0 (how the old settings form stored zero).
sub writeup_hide_rules
{
  my ($self, $user) = @_;

  my $default = $self->CONF->writeuplowrepthreshold;
  return { threshold => $default, unfavorite => {} } if !$user || $user->is_guest;

  my $VARS = $user->VARS || {};
  my %unfavorite = map { $_ => 1 } grep { /^\d+$/ } split(/,/, $VARS->{unfavoriteusers} // '');

  my $threshold = $default;
  if (defined $VARS->{repThreshold})
  {
    my $setting = $VARS->{repThreshold};
    if ($setting eq 'none') { $threshold = undef }
    elsif ($setting =~ /^\s*$/) { $threshold = 0 }
    elsif ($setting =~ /^\s*(-?\d+)\s*$/) { $threshold = int($1) }
  }

  return { threshold => $threshold, unfavorite => \%unfavorite };
}

# True when the viewer's rules hide this writeup. A viewer always sees their own writeups.
sub writeup_is_hidden
{
  my ($self, $writeup, $user, $rules) = @_;

  return 0 if $user && !$user->is_guest && $writeup->author_user == $user->node_id;
  return 1 if $rules->{unfavorite}{$writeup->author_user};
  return 1 if defined($rules->{threshold}) && ($writeup->reputation // 0) <= $rules->{threshold};
  return 0;
}

# One of the site's housekeeping e2nodes (Configuration.pm's maintenance_nodes). Writeups there
# earn nothing and stay out of New Writeups.
sub is_maintenance
{
  my ($self) = @_;
  my $id = $self->node_id;
  return (grep { $_ == $id } @{$self->CONF->maintenance_nodes}) ? 1 : 0;
}

# The lock that stops new writeups being added, if it has one (a nodelock row: reason and who)
sub nodelock
{
  my ($self) = @_;
  return $self->DB->sqlSelectHashref('*', 'nodelock', 'nodelock_node=' . $self->node_id);
}

# Where a new writeup of this type goes among the others: a lede first, anything else last but ahead of
# Webster 1913. Undefined is the end.
sub place_for
{
  my ($self, $writeuptype) = @_;
  return 0 if $writeuptype->title eq 'lede';

  my $webster = $self->DB->getNode('Webster 1913', 'user') or return;
  # In a list, because a lookup that finds nothing is 0 otherwise, and that's first place
  my ($place) = $self->DB->sqlSelect('ng.orderby', 'nodegroup ng JOIN node n ON ng.node_id=n.node_id',
    'ng.nodegroup_id=' . $self->node_id . " AND n.author_user=$webster->{node_id}");
  return $place;
}

# Content Editors own every e2node, so they can edit it and whoever made it can't
sub on_insert
{
  my ($self, $user) = @_;
  my $row = $self->NODEDATA;
  $row->{createdby_user} = $row->{author_user} || ($user ? $user->node_id : undef);
  $row->{author_user} = $self->_content_editors;
  $self->DB->updateNode($row, -1);
  return;
}

sub on_save
{
  my ($self) = @_;
  my $row = $self->NODEDATA;
  if ($row->{author_user} != $self->_content_editors)
  {
    $row->{createdby_user} = $row->{author_user};
    $row->{author_user} = $self->_content_editors;
    $self->DB->updateNode($row, -1);
  }
  $self->repair('keep the order');
  return;
}

# Its writeups become drafts again
sub on_delete
{
  my ($self, $user) = @_;
  return unless $user;
  foreach my $id (@{$self->NODEDATA->{group} || []})
  {
    my $writeup = $self->APP->node_by_id($self->DB->getId($id)) or next;
    $writeup->unpublish($user, 'parent node deleted') if $writeup->type->title eq 'writeup';
  }
  return;
}

sub _content_editors { return $_[0]->DB->getId($_[0]->DB->getNode('Content Editors', 'usergroup')) }

# Put its group right: only writeups, each of them once, titled after it, pointing back to it, and with no
# link left over from when they were drafts. They go in the usual order too, unless $keep_order is given or an
# editor has locked the order.
sub repair
{
  my ($self, $keep_order) = @_;
  my ($DB, $row) = ($self->DB, $self->NODEDATA);
  $keep_order = 1 if $row->{orderlock_user};
  my $parent_node = $DB->getId($DB->getNode('parent_node', 'linktype'));

  my (%seen, @writeups);
  my $changed = !$keep_order;
  foreach my $id (@{$row->{group} || []})
  {
    my $writeup = $DB->getNodeById($id);
    unless ($writeup && $writeup->{type}{title} eq 'writeup' && !$seen{$id}++)
    {
      $changed = 1;
      next;
    }
    my $writeuptype = $DB->getNodeById($writeup->{wrtype_writeuptype});
    $writeup->{title} = "$row->{title} (" . ($writeuptype ? $writeuptype->{title} : '') . ')';
    $writeup->{parent_e2node} = $self->node_id;
    $DB->updateNode($writeup, -1);
    $DB->sqlDelete('links', "from_node=$writeup->{node_id} AND linktype=$parent_node");
    push @writeups, $writeup;
  }

  unless ($keep_order)
  {
    my $place = 0;
    my %place = map { $_ => $place++ } @{$self->usual_order};
    @writeups = sort { $place{$a->{node_id}} <=> $place{$b->{node_id}} } @writeups;
  }

  # Only then, or saving it (which repairs it) would never end
  return unless $changed;
  $DB->replaceNodegroup($row, \@writeups, -1);
  $DB->updateNode($row, -1);
  return;
}

# The order its writeups are in now, as ids, whatever copy of it this is
sub writeup_order
{
  my ($self) = @_;
  return $self->DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id=? ORDER BY orderby, nodegroup_rank',
    undef, $self->node_id);
}

# The order they'd be in if no editor had changed it: ledes, then the rest from the oldest, then Webster 1913
sub usual_order
{
  my ($self) = @_;
  my ($lede, $webster) = map { $_ ? $_->{node_id} : 0 }
    scalar $self->DB->getNode('lede', 'writeuptype'), scalar $self->DB->getNode('Webster 1913', 'user');
  return $self->DB->{dbh}->selectcol_arrayref('SELECT ng.node_id FROM nodegroup ng
      JOIN writeup ON writeup_id=ng.node_id JOIN node n ON n.node_id=ng.node_id
    WHERE ng.nodegroup_id=?
    ORDER BY CASE WHEN wrtype_writeuptype=? THEN 0 WHEN n.author_user=? THEN 2 ELSE 1 END, publishtime, ng.orderby',
    undef, $self->node_id, $lede, $webster);
}

# Put its writeups in this order. $how is for the security log.
sub reorder
{
  my ($self, $user, $ids, $how) = @_;
  my $before = $self->writeup_order;
  my $place = 0;
  $self->DB->sqlUpdate('nodegroup', { orderby => $place++ }, 'nodegroup_id=' . $self->node_id . ' AND node_id=' . int $_) foreach @$ids;

  # updateNode doesn't write the group's rows, so tell every worker, and drop this one's copy
  $self->DB->getCache->incrementGlobalVersion($self->NODEDATA);
  $self->DB->getCache->removeNode($self->NODEDATA);
  return $self->log_reorder($user, $before, $how);
}

# If they aren't in the order they were, log who did it and what the order was. Writeups that have come or
# gone since don't count, and those at either end that didn't move aren't listed.
sub log_reorder
{
  my ($self, $user, $before, $how) = @_;
  my $after = $self->writeup_order;
  my (%was, %is);
  @was{@$before} = ();
  @is{@$after} = ();
  my @from = grep { exists $is{$_} } @$before;
  my @to   = grep { exists $was{$_} } @$after;

  while (@from && $from[0] == $to[0])   { shift @from; shift @to }
  while (@from && $from[-1] == $to[-1]) { pop @from; pop @to }
  return 0 unless @from;

  my $names = sub { join ', ', map { my $writeup = $self->APP->node_by_id($_); $writeup ? $writeup->author->title : $_ } @_ };
  Everything::SecurityLog->record(SECLOG_WRITEUP_REORDER, $user,
    "$how. Was: " . $names->(@from) . '. Now: ' . $names->(@to), $self);
  return 1;
}

# Its writeups' notes are shown with its own. Those say whose writeup it is.
sub _editor_notes_sql
{
  my ($self) = @_;
  my $id = int $self->node_id;
  return "SELECT notetext, nodenote_id, nodenote_nodeid, noter_user, timestamp, node.author_user
    FROM nodenote LEFT JOIN writeup ON writeup_id = nodenote_nodeid LEFT JOIN node ON node_id = writeup_id
    WHERE nodenote_nodeid = $id OR parent_e2node = $id
    ORDER BY nodenote_nodeid, timestamp, nodenote_id";
}

# The drafts attached to this e2node (parent_node links) that the viewer may read: their own,
# ones shared with them, public and findable ones, and for editors those up for review or removed.
# Newest first, without the text.
sub attached_drafts
{
  my ($self, $user) = @_;
  return [] if !$user || $user->is_guest;

  my $rows = $self->DB->{dbh}->selectall_arrayref(
    q|SELECT node.node_id, node.title, node.author_user, status.title AS status
      FROM links
      JOIN node AS linktype ON linktype.node_id = links.linktype
        AND linktype.title = 'parent_node' AND linktype.type_nodetype = ?
      JOIN node ON node.node_id = links.from_node AND node.type_nodetype = ?
      JOIN draft ON draft.draft_id = node.node_id
      LEFT JOIN node AS status ON status.node_id = draft.publication_status
      WHERE links.to_node = ?
      ORDER BY node.createtime DESC, node.node_id DESC|,
    { Slice => {} },
    $self->DB->getType('linktype')->{node_id}, $self->DB->getType('draft')->{node_id}, $self->node_id);

  my @drafts;
  foreach my $row (@{$rows || []})
  {
    my $draft = $self->APP->node_by_id($row->{node_id});
    next unless $draft && $draft->can_read_node($user);
    my $author = $self->APP->node_by_id($row->{author_user}) or next;
    push @drafts, {
      node_id => int($row->{node_id}),
      title   => $row->{title},
      status  => $row->{status} // 'unknown',
      author  => { node_id => int($author->node_id), title => $author->title },
    };
  }
  return \@drafts;
}

sub createdby_user
{
  my ($self) = @_;
  return $self->NODEDATA->{createdby_user};
}

# Where the e2node's firm links go, with the note beside each one if it has one
method firmlinks
{
  return $firmlinks //= $self->_read_firmlinks;
}

sub _read_firmlinks
{
  my ($self) = @_;
  my $linktype = $self->APP->node_by_name("firmlink","linktype");

  my $links = [];
  my $csr = $self->DB->sqlSelectMany(
    'links.to_node, note.firmlink_note_text',
    'links
    LEFT JOIN firmlink_note AS note
      ON note.from_node = links.from_node
      AND note.to_node = links.to_node',
    "links.linktype=".$linktype->node_id." AND links.from_node=".$self->node_id);

  while(my $row = $csr->fetchrow_hashref)
  {
    my $node = $self->APP->node_by_id($row->{to_node}) or next;
    my $link = $node->json_reference;
    $link->{note_text} = $row->{firmlink_note_text} if $row->{firmlink_note_text};
    push @$links, $link;
  }

  return $links;
}

# Who made it (for members), its firmlinks, and what else has the same title
sub page_header
{
  my ($self, $viewer) = @_;
  my %header = $self->header_firmlinks;

  my $creator = $viewer->is_guest ? undef : $self->APP->node_by_id($self->createdby_user || $self->author_user);
  $header{createdby} = { node_id => $creator->node_id, title => $creator->title, createtime => $self->createtime || '' } if $creator;

  my $namesakes = $self->_namesakes($viewer);
  $header{isAlso} = $namesakes if @$namesakes;
  return \%header;
}

# (firmlinks => [ { node_id, title, note } ]) by title, or nothing if it has none
sub header_firmlinks
{
  my ($self) = @_;
  my @links = map { { node_id => $_->{node_id}, title => $_->{title}, note => $_->{note_text} // '' } } @{$self->firmlinks};
  return @links ? (firmlinks => [ sort { lc $a->{title} cmp lc $b->{title} } @links ]) : ();
}

# Other nodes with its title that they may see: { node_id, type }, and forwardTo with who gets messages sent to that name
sub _namesakes
{
  my ($self, $viewer) = @_;
  my $ids = $self->DB->{dbh}->selectcol_arrayref('SELECT node_id FROM node WHERE title = ? AND node_id <> ? ORDER BY node_id',
    undef, $self->title, $self->node_id) || [];

  my @found;
  foreach my $node (map { $self->APP->node_by_id($_) || () } @$ids)
  {
    my $type = $node->type->title;
    next if $type eq 'draft' || !$node->can_read_node($viewer);
    my $forward = $type eq 'user' ? $self->APP->node_by_id($node->NODEDATA->{message_forward_to} || 0) : undef;
    push @found, {
      node_id => $node->node_id,
      type    => $type,
      $forward ? (forwardTo => { node_id => $forward->node_id, title => $forward->title }) : (),
    };
  }
  return \@found;
}

sub softlinks
{
  my ($self, $user) = @_;

  # Maintenance nodes (E2 Nuke Request, Broken nodes, ...) collect links to unrelated nodes
  return [] if $self->is_maintenance;

  # Check if user has disabled softlinks via preference
  unless ($user->is_guest) {
    my $user_vars = $user->VARS;
    return [] if $user_vars->{noSoftLinks};
  }

  my $limit = 48;
  $limit = 24 if $user->is_guest;
  $limit = 64 if $user->is_editor;

  my $csr = $self->DB->{dbh}->prepare('select node.type_nodetype, node.title, links.hits, links.to_node from links use index (linktype_fromnode_hits), node where links.from_node='.$self->node_id.' and links.to_node = node.node_id and links.linktype=0 order by links.hits desc limit '.$limit);

  $csr->execute;
  my $softlinks = [];
  my @node_ids;
  while (my $link = $csr->fetchrow_hashref)
  {
    push @$softlinks, {"node_id" => int($link->{to_node}), "title" => $link->{title}, "type" => "e2node", "hits" => int($link->{hits})};
    push @node_ids, $link->{to_node};
  }

  # Determine which nodes are "filled" (have writeups in nodegroup)
  # A nodeshell is an e2node with no writeups - shown in red to logged-in users
  if (@node_ids) {
    my $placeholders = join(',', ('?') x scalar(@node_ids));
    my $filled_ids = $self->DB->{dbh}->selectcol_arrayref(
      "SELECT DISTINCT nodegroup_id FROM nodegroup WHERE nodegroup_id IN ($placeholders)",
      {},
      @node_ids
    );
    my %filled_hash = map { $_ => 1 } @$filled_ids;

    foreach my $link (@$softlinks) {
      $link->{filled} = exists $filled_hash{$link->{node_id}} ? \1 : \0;
    }
  }

  return $softlinks;
}

sub metadescription
{
  my ($self) = @_;

  # Get the highest-rated writeup from this e2node
  my $group = $self->group || [];
  return $self->SUPER::metadescription unless scalar(@$group) > 0;

  # Find the writeup with the highest reputation
  my $best_writeup;
  my $best_rep = -999999;

  foreach my $writeup (@$group) {
    my $rep = $writeup->reputation || 0;
    if ($rep > $best_rep) {
      $best_rep = $rep;
      $best_writeup = $writeup;
    }
  }

  return $self->SUPER::metadescription unless $best_writeup;

  # Use the writeup's metadescription
  return $best_writeup->metadescription;
}

sub publishtime
{
  my ($self) = @_;

  # Get the most recent publishtime across all writeups in this e2node
  my $group = $self->group || [];
  return unless scalar(@$group) > 0;

  my $most_recent;

  foreach my $writeup (@$group) {
    my $pt = $writeup->publishtime;
    next unless $pt && $pt ne '0000-00-00 00:00:00';

    if (!$most_recent || $pt gt $most_recent) {
      $most_recent = $pt;
    }
  }

  return $most_recent;
}

sub insert {
 my ($self, $user, $data) = @_;

 my $newnode = $self->SUPER::insert($user, $data);
 return unless $newnode;  # Parent insert failed
 $newnode->update($user, {"author_user" => $self->APP->node_by_name("Content Editors","usergroup")->node_id});
 return $newnode;
}

# $count e2nodes that aren't empty, any of them as likely as another: { node_id, title } of each. It draws ids, and
# keeps those that are one: about one in six is, here. Counting them all, or skipping to the 100,000th, reads them all.
sub random
{
  my ($class, $count) = @_;
  $count = int($count || 1);
  my $dbh = $class->DB->getDatabaseHandle;
  my $select = 'SELECT node_id, title FROM node JOIN e2node ON e2node_id = node_id
    WHERE EXISTS (SELECT 1 FROM nodegroup WHERE nodegroup_id = e2node_id)';

  my $last = $dbh->selectrow_array('SELECT MAX(e2node_id) FROM e2node') or return [];
  my %found;
  for (my $try = 0; $try < 5 && keys %found < $count; $try++)
  {
    my $drawn = join ',', map { 1 + int(rand($last)) } 1 .. 20 * $count;
    $found{$_->{node_id}} = $_ foreach @{ $dbh->selectall_arrayref("$select AND node_id IN ($drawn)", { Slice => {} }) || [] };
  }

  # On a small site hardly any id is one, and there aren't many to go through
  my $found = keys %found >= $count ? [ values %found ]
    : $dbh->selectall_arrayref("$select ORDER BY RAND() LIMIT $count", { Slice => {} }) || [];
  my @random = shuffle @$found;
  return [ splice(@random, 0, $count) ];
}

1;
