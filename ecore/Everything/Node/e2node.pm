use Object::Pad;

class Everything::Node::e2node :isa(Everything::Node) :does(Everything::Node::helper::group);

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
  my ($group, $hidden) = ([], 0);
  foreach my $writeup (@{$self->group || []})
  {
    if ($rules && $self->writeup_is_hidden($writeup, $user, $rules))
    {
      $hidden++;
      next;
    }
    push @$group, $writeup->single_writeup_display($user);
  }
  return ($group, $hidden);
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
  return $self->APP->isMaintenanceNode($self->NODEDATA) ? 1 : 0;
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
sub firmlinks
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

1;
