use Object::Pad;

class Everything::Node;

use Carp ();
use Encode ();
use HTML::Entities qw(decode_entities);
use Everything::Dates;
use Everything::Links;
use Everything::PageDescriptions;
use Everything::Parameters;
use Everything::SecurityLog qw(SECLOG_PARAMETER_CHANGE);

use Everything::Node::null;
use Everything::XML;

use Everything::Globals;
use Everything::Settings;

## no critic (ProhibitBuiltinHomonyms)

# The node's row. A node object is made from it, and there's no other way in.
field $NODEDATA :param :reader;
sub BUILDARGS { my ($class, $row) = @_; return (NODEDATA => $row) }
ADJUST { die "a node is made from its row\n" unless ref $NODEDATA eq 'HASH' }

# $node->{title} is a mistake: that's $node->title, or $node->NODEDATA->{title}. It finds nothing, and says
# where it was in the log.
use overload '%{}' => sub { Carp::carp('A node object was used as a hash'); return {} }, fallback => 1;

field $author;
field $notes;
method author { return $author //= $self->_build_author }
method notes { return $notes //= $self->_build_notes }
sub is_group { return 0 }

# Put a note on it, from $user or the site itself. Editors see who it's from: the text needn't say.
method add_note
{
  my ($text, $user) = @_;
  $self->DB->sqlInsert('nodenote', { nodenote_nodeid => $self->node_id, noter_user => $user ? $user->node_id : 0, notetext => $text });
  undef $notes;
  return $self->DB->{dbh}->last_insert_id(undef, undef, 'nodenote', 'nodenote_id') || 0;
}

# The notes an editor sees with it, by node and then from the oldest: its own, those on a writeup's e2node, and
# those on an e2node's writeups. Each says who it's from as noter_username. The oldest ones, from user 1, say
# so in their text instead: those are marked legacy_format. One from user 0 is the site's own.
sub editor_notes
{
  my ($self) = @_;
  my $notes = $self->DB->{dbh}->selectall_arrayref($self->_editor_notes_sql, { Slice => {} }) || [];
  foreach my $note (@$notes)
  {
    my $from = $note->{noter_user} or next;
    if ($from == 1) { $note->{legacy_format} = 1; next }
    my $noter = $self->APP->node_by_id($from) or next;
    $note->{noter_username} = $noter->title;
  }
  return $notes;
}

sub _editor_notes_sql
{
  my ($self, @other_nodes) = @_;
  return 'SELECT notetext, nodenote_id, nodenote_nodeid, noter_user, timestamp FROM nodenote WHERE nodenote_nodeid IN ('
    . join(',', map { int } $self->node_id, @other_nodes) . ') ORDER BY nodenote_nodeid, timestamp, nodenote_id';
}

# What's above its text besides its title, for this viewer. See the ones that have something: e2node and writeup.
sub page_header { return {} }

# The categories it's in, by title, each with what comes before and after it there (unless without_places)
sub categories
{
  my ($self, %how) = @_;
  my $linktype = $self->APP->node_by_name('category', 'linktype') or return [];
  my $ids = $self->DB->{dbh}->selectcol_arrayref('SELECT from_node FROM links JOIN node ON node_id = from_node
    WHERE to_node = ? AND linktype = ? ORDER BY title', undef, $self->node_id, $linktype->node_id) || [];

  my @categories;
  foreach my $category (map { $self->APP->node_by_id($_) } @$ids)
  {
    next unless $category->isa('Everything::Node::category');
    my $maintainer = $self->APP->node_by_id($category->author_user);
    push @categories, {
      node_id         => $category->node_id,
      title           => $category->title,
      author_user     => $category->author_user,
      author_username => $maintainer ? $maintainer->title : undef,
      is_public       => $category->is_public,
      $how{without_places} ? () : %{$category->place_of($self)},
    };
  }
  return \@categories;
}

# A parameter set on this node (see Everything::Parameters), or undef
sub parameter
{
  my ($self, $name) = @_;
  return scalar $self->DB->getNodeParam($self->node_id, $name);
}

# Set one, for $by (a user object; the site itself if there isn't one). Whether they may is for the caller to have
# asked. Returns false if this node can't have that parameter, or the parameter can't have that value.
sub set_parameter
{
  my ($self, $name, $value, $by) = @_;
  return 0 unless Everything::Parameters->for_type($self->type->title)->{$name // ''} && Everything::Parameters->takes($name, $value);
  $self->DB->setNodeParam($self->node_id, $name, $value);
  Everything::SecurityLog->record(SECLOG_PARAMETER_CHANGE, $by, "Set parameter '$name' as '$value' on '" . $self->title . q{'}, $self);
  return 1;
}

# Take one off. Returns false if this node can't have that parameter.
sub remove_parameter
{
  my ($self, $name, $by) = @_;
  return 0 unless Everything::Parameters->for_type($self->type->title)->{$name // ''};
  $self->DB->deleteNodeParam($self->node_id, $name);
  Everything::SecurityLog->record(SECLOG_PARAMETER_CHANGE, $by, "Deleted parameter '$name' from '" . $self->title . q{'}, $self);
  return 1;
}

# Whether this node can be bookmarked, or given an editor's cool: $action is bookmark or cool. It can unless that's
# turned off for the node or for its type, and a node can have it turned back on.
sub allows
{
  my ($self, $action) = @_;
  return 1 unless $self->parameter("disable_$action") || $self->type->parameter("disable_$action");
  return $self->parameter("override_disable_$action") ? 1 : 0;
}

# The row as somebody just saved or read it
method _set_row { ($NODEDATA) = @_; return $self }

sub id
{
  my $self = shift;
  return $self->NODEDATA->{node_id};
}

sub node_id
{
  my $self = shift;
  return $self->NODEDATA->{node_id};
}

sub title
{
  my $self = shift;
  return $self->NODEDATA->{title};
}

sub type
{
  my $self = shift;
  my $type_nodetype = $self->NODEDATA->{type_nodetype};

  # Handle self-referential nodetype (e.g., nodetype nodetype where type_nodetype == node_id)
  # This avoids cache issues with node_by_id for node 1
  if ($type_nodetype == $self->NODEDATA->{node_id}) {
    return $self;
  }

  return $self->APP->node_by_id($type_nodetype);
}

sub author_user
{
  my $self = shift;
  return $self->NODEDATA->{author_user};
}

sub _build_author
{
  my $self = shift;
  return $self->APP->node_by_id($self->author_user) || Everything::Node::null->new;
}

sub can_read_node
{
  my ($self, $user) = @_;

  return $self->DB->canReadNode($user->NODEDATA, $self->NODEDATA);
}

sub can_update_node
{
  my ($self, $user) = @_;
  return $self->DB->canUpdateNode($user->NODEDATA, $self->NODEDATA);
}

sub can_delete_node
{
  my ($self, $user) = @_;
  return $self->DB->canDeleteNode($user->NODEDATA, $self->NODEDATA);
}

sub json_reference
{
  my ($self) = @_;
  my $row = $self->NODEDATA;
  return { node_id => int($row->{node_id}), title => $row->{title}, type => $row->{type} ? $row->{type}{title} : $self->type->title };
}

# The same for an id, which may be of nothing
sub reference_to
{
  my ($class, $id) = @_;
  my $node = $class->DB->getNodeById($id);
  return $node ? { node_id => int($node->{node_id}), title => $node->{title}, type => $node->{type}{title} }
    : { node_id => 0, title => '(unknown)', type => '(unknown)' };
}

sub json_display
{
  my $self = shift;
  my $values = $self->json_reference(@_);

  # Handle missing/deleted authors gracefully
  my $author = $self->author;
  if ($author && $author->can('json_reference')) {
    $values->{author} = $author->json_reference;
  } else {
    $values->{author} = undef;
  }

  $values->{createtime} = Everything::Dates->iso($self->createtime);

  return $values;
}

sub insert
{
  my ($self, $user, $data) = @_;

  my $title = $data->{title};
  unless(defined $title)
  {
    # Everything::Node::insert: Didn't get a title in the data hash, returning
    return;
  }

  delete $data->{title};

  my $new_node_id = $self->DB->insertNode($title, $self->typeclass, $user->NODEDATA,$data, "skip maintenances");
  unless($new_node_id)
  {
    # Did not get good node_id back from insertNode. Returning
    return;
  }

  $self->_set_row($self->DB->getNodeById($new_node_id));
  return $self;
}

# Runs once after a new node of this type is made or copied, by $user: what the type needs
# beyond its own row. Whatever makes one calls it.
sub created
{
  my ($self, $user) = @_;
  return;
}

# What NodeBase calls whoever inserts, saves or deletes a node of this type, unless it's told not to
# ('skip maintenance'): just after the first two, just before the third. $user is who's making the
# request, and nobody in a job. Saving it in on_save calls on_save again.
sub on_insert { return }
sub on_save   { return }
sub on_delete { return }

# Makes a group the owner, so its members can edit the node
sub give_to
{
  my ($self, $group) = @_;
  $self->NODEDATA->{author_user} = $self->DB->getId($self->DB->getNode($group, 'usergroup'));
  $self->DB->updateNode($self->NODEDATA, -1);
  return;
}

sub can_create_type
{
  my ($self, $user) = @_;

  return $self->DB->canCreateNode($user->NODEDATA, $self->DB->getType($self->typeclass));
}

sub typeclass
{
  my ($self) = @_;
  my $string = ref($self);
  $string =~ s/.*:://g;
  return $string;
}


sub createtime
{
  my ($self) = @_;
  return $self->NODEDATA->{createtime};
}

sub update
{
  my ($self, $user, $data) = @_;

  my $updater_title = undef;
  my $user_struct = undef;
  if($user and $user eq '-1')
  {
    $updater_title = 'root';
    $user_struct = -1;
  }else{
    $updater_title = $user->title;
    $user_struct = $user->NODEDATA;
  }

  my $NODEDATA = $self->NODEDATA;
  foreach my $key (keys %$data)
  {
    $NODEDATA->{$key} = $data->{$key};
  }
  $self->_set_row($NODEDATA);
  if($self->DB->updateNode($self->NODEDATA, $user_struct, undef, "skip maintenance"))
  {
    my $newnode = $self->APP->node_by_id($self->node_id);
    return $newnode;
  }else{
    return;
  }
}

sub delete
{
  my ($self, $user) = @_;

  return $self->DB->nukeNode($self->NODEDATA, $user->NODEDATA);
}

sub field_whitelist
{
  my ($self, $user) = @_;

  return [];
}

# A title as one may be: no brackets, bars or angle brackets, which links use, and no spaces at the ends or repeated.
# A class method. With $keep_spaces false, the spaces are left alone.
sub clean_title
{
  my ($class, $title, $tidy_spaces) = @_;
  $title //= '';
  return '' if $title eq '?';
  $title =~ tr/[]|<>//d;
  $title =~ s/&quot;/"/g;
  $title = $title =~ s/^\s*|\s*$//gr =~ s/\s+/ /gr if $tidy_spaces // 1;
  return $title;
}

# The address to give search engines, and anyone who asks for the node some other way. The front pages have the site's
# own; path() is where they are too.
sub canonical_url
{
  my ($self) = @_;
  return Everything::Links->is_front_page($self->node_id) ? '/' : $self->path;
}

sub path
{
  my ($self) = @_;
  my $type = $self->NODEDATA->{type};
  return Everything::Links->path(type => $type->{title}, title => $self->title, node_id => $self->node_id, by_title => $type->{restrictdupes});
}

# Text for <meta name="description"> (what search engines show as the excerpt), the JSON-LD
# description and the client-side <head>. RAW, entity-decoded text: the consumers escape it
# (see Everything::PageMetadata). Escaping here as well made search results show "&quot;".
sub metadescription
{
  my ($self) = @_;
  my $own = $self->type->title =~ /^(?:superdoc|superdocnolinks|fullpage)$/ ? Everything::PageDescriptions::for_title($self->title) : undef;
  return $own // "Everything2 is a community for fiction, nonfiction, poetry, reviews, and more. Get writing help or enjoy nearly a half million pieces of original writing.";
}

# A node's HTML and E2 links as plain text, on one line
sub plain_text
{
  my ($self, $doctext) = @_;
  $doctext //= '';

  # Line and paragraph breaks become spaces, so paragraphs don't run together; then the
  # remaining tags go.
  $doctext =~ s{<\s*(?:br|hr|/p|/div|/li|/h[1-6]|/blockquote|/pre|/tr|/td|/th|/dd|/dt)\b[^>]*>}{ }gi;
  $doctext =~ s/<[^>]+>//g;

  # Parse E2 link syntax - keep the display text
  # [target|display text] -> display text
  # [simple link] -> simple link
  $doctext =~ s/\[([^\]|]+)\|([^\]]+)\]/$2/g;  # pipelinks: keep display text
  $doctext =~ s/\[([^\]]+)\]/$1/g;              # simple links: keep link text

  # Every entity to its character: named, decimal and hex (after the tags are gone, so an
  # escaped "&lt;b&gt;" in the text stays text). Old writeups use Windows-1252 numbers
  # (&#149; for a bullet), which browsers show as cp1252, so map those the same way.
  $doctext = decode_entities($doctext);
  $doctext =~ s/([\x{80}-\x{9F}])/Encode::decode('cp1252', chr(ord($1)))/ge;

  # Normalize whitespace, including no-break spaces and stray control characters
  $doctext =~ s/[\s\x{A0}\x{00}-\x{1F}\x{7F}]+/ /g;
  $doctext =~ s/^\s+|\s+$//g;

  return $doctext;
}

# The first 160 characters or so, about what a search result shows, cut between words
sub excerpt
{
  my ($self, $text) = @_;
  return $text unless length($text) > 160;
  $text = substr($text, 0, 157);
  $text =~ s/\s+\S*$//;
  return $text . '...';
}

sub is_null
{
  my ($self) = @_;
  return 0;
}

sub _build_notes
{
  my ($self) = @_;

  my $csr = $self->DB->sqlSelectMany("*", "nodenote", "nodenote_nodeid=".$self->node_id." order by timestamp desc, nodenote_id desc");

  my $outdata = [];
  while(my $row = $csr->fetchrow_hashref)
  {
    push @{$outdata}, $row;
  }

  return $outdata;
}

sub cache_refresh
{
  my ($self) = @_;
  return $self->_set_row($self->DB->getNodeById($self->node_id,'force'))->NODEDATA;
}

sub clone
{
  my ($self, $new_title, $user) = @_;

  unless($new_title)
  {
    # Must provide a title for the cloned node
    return;
  }

  unless($user)
  {
    # Must provide a user for the clone operation
    return;
  }

  # Create a copy of the node data
  my %cloned_data = %{$self->NODEDATA};

  # Remove fields that should not be copied to the new node
  delete $cloned_data{node_id};     # New node gets new ID
  delete $cloned_data{type};        # Type is set by insertNode
  delete $cloned_data{group};       # Group should be recalculated
  delete $cloned_data{title};       # Using the new title instead
  delete $cloned_data{_ORIGINAL_VALUES}; # Internal tracking field

  # Insert the cloned node with the new title
  my $new_node_id = $self->DB->insertNode($new_title, $self->type->NODEDATA, $user->NODEDATA, \%cloned_data);

  unless($new_node_id)
  {
    # Failed to create cloned node
    return;
  }

  my $copy = $self->APP->node_by_id($new_node_id);
  $copy->created($user);
  return $copy;
}

sub to_xml
{
  my ($self, $except) = @_;

  $except ||= [];
  my $NODE = $self->NODEDATA;

  # Create a copy of the node so we can modify it
  my %newhash = %$NODE;
  my $N = \%newhash;

  # Fields to exclude from XML export
  # Includes sensitive user data that should never be exposed publicly
  my @NOFIELDS = (
    # Internal/system fields
    'hits',
    'createtime',
    'table',
    'type',
    'lasttime',
    'lockedby_user',
    'locktime',
    'tableArray',
    'resolvedInheritance',
    'nltext',
    'sqltablelist',
    # Sensitive user fields - security critical
    'passwd',
    'email',
    'salt',
    'user_salt',
    'validationkey',
    'session_id',
    # User vars field may contain sensitive settings
    'vars',
  );

  push @NOFIELDS, @$except if $except;

  # Remove excluded fields
  foreach (@NOFIELDS) {
    delete $N->{$_} if exists $N->{$_};
  }

  # Remove all fields ending in _id (node references stored as IDs)
  foreach (keys %$N) {
    delete $N->{$_} if /_id$/;
  }

  my $XMLGEN = Everything::XML::generator();
  my @parts = ($XMLGEN->INFO('rendered by Everything::Node->to_xml()'), "\n");

  # Get table information for field attributes
  my @tables = @{$NODE->{type}{tableArray}};
  push @tables, 'node';

  my %fieldtable;
  foreach my $table (@tables) {
    my @fields = $self->DB->getFields($table);
    foreach (@fields) {
      $fieldtable{$_} = $table if (exists $N->{$_});
    }
  }

  # Generate XML for each field
  my @keys = sort {$a cmp $b} (keys %$N);
  foreach my $field (@keys) {
    my %attr = (table => $fieldtable{$field});
    push @parts, "\t";

    if (ref $N->{$field} eq "ARRAY") {
      # Handle group fields (arrays of node references)
      delete $attr{table};
      push @parts, $self->_group_to_xml($field, $N->{$field}, \%attr, $XMLGEN);
    } elsif ($field eq 'vars') {
      # Handle vars hash
      push @parts, $self->_vars_to_xml($field, Everything::Settings->of($N), \%attr, $XMLGEN);
    } elsif ($field =~ /_\w+$/ and defined($N->{$field}) and $N->{$field} =~ /^\d+$/) {
      # Handle node references (fields ending with underscore+word that contain numeric IDs)
      push @parts, $self->_noderef_to_xml($field, $N->{$field}, \%attr, $XMLGEN);
    } else {
      # Regular field
      push @parts, $self->_gen_tag($field, \%attr, $XMLGEN, $N->{$field});
    }
  }

  return $XMLGEN->NODE(@parts);
}

# One element and a newline, as a list to pass on as content. @content is text or generator
# output; the generator escapes the text.
sub _gen_tag
{
  my ($self, $tag, $PARAMS, $XMLGEN, @content) = @_;
  return unless $tag;
  $PARAMS ||= {};

  return ($XMLGEN->$tag($PARAMS, @content), "\n");
}

sub _vars_to_xml
{
  my ($self, $tag, $VARS, $PARAMS, $XMLGEN) = @_;
  $PARAMS ||= {};
  my @vars = ("\n");

  foreach my $key (keys %$VARS) {
    push @vars, "\t\t";
    if ($key =~ /_(\w+)$/ and $VARS->{$key} =~ /^\d+$/) {
      # This is a node reference
      push @vars, $self->_noderef_to_xml($key, $VARS->{$key}, {}, $XMLGEN);
    } else {
      push @vars, $self->_gen_tag($key, {}, $XMLGEN, $VARS->{$key});
    }
  }

  return $self->_gen_tag($tag, $PARAMS, $XMLGEN, @vars, "\t");
}

sub _group_to_xml
{
  my ($self, $tag, $group, $PARAMS, $XMLGEN) = @_;
  $PARAMS ||= {};
  my @ingroup = ("\n");
  my $count = 1;

  foreach (@$group) {
    my $localtag = "groupnode" . $count++;
    push @ingroup, "\t\t", $self->_noderef_to_xml($localtag, $_, {table => 'nodegroup'}, $XMLGEN);
  }

  return $self->_gen_tag($tag, $PARAMS, $XMLGEN, @ingroup, "\t");
}

sub _noderef_to_xml
{
  my ($self, $tag, $node_id, $PARAMS, $XMLGEN) = @_;
  $PARAMS ||= {};

  my $POINTED_TO = $self->DB->getNodeById($node_id);
  my ($title, $typetitle);

  if (keys %$POINTED_TO) {
    $title = $POINTED_TO->{title};
    $typetitle = $POINTED_TO->{type}{title};
  } else {
    # This can happen with the '-1' field values when nodetypes are inherited
    $title = $node_id;
    $typetitle = "literal_value";
  }

  $PARAMS->{type} = $typetitle;
  return $self->_gen_tag($tag, $PARAMS, $XMLGEN, $title);
}

1;
