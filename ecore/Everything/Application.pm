package Everything::Application;
use strict;
use warnings;

use Everything;
use Everything::Log;

use Scalar::Util qw(blessed);

sub new
{
	my ($class, $db, $conf) = @_;
	return bless {"db" => $db, "conf" => $conf}, $class;
}


# The user object, for asking has_role and the like, from what the older methods here are handed: a row,
# an id or the object itself. The guest account when it isn't anyone.
sub _user
{
	my ($this, $user) = @_;
	return $user if blessed($user) && $user->isa('Everything::Node::user');
	my $object = ref $user eq 'HASH' && $user->{type} ? $this->get_blessed_node($user)
		: $this->node_by_id((ref $user eq 'HASH' ? $user->{node_id} : $user) // 0);
	return $object && $object->isa('Everything::Node::user') ? $object : $this->node_by_id($this->{conf}->guest_user);
}

sub isGuest
{
  my ($this, $user) = @_;
  return unless defined $user;
  my $userid = undef;
  if(ref $user eq "")
  {
    $userid = $user;
  }elsif(blessed($user) && $user->isa('Everything::Node')){
    # A node object isn't a hash: ask it for its id. Limited to Everything::Node so a blessed
    # non-node hashref that does carry {node_id} keeps the hashref path below.
    $userid = $user->node_id;
  }else{
    $userid = $user->{node_id};
  }

  return 0 unless defined $userid;
  return ($this->{conf}->guest_user == $userid);
}

sub inDevEnvironment
{
	my ($this) = @_;
	return $this->{conf}->environment eq "development";
}

# Whether a user may read a node: the node type's readers plus any per-node rule the node's
# Everything::Node class adds in can_read_node (drafts, discussions, collaborations). Takes the node
# and user as blessed nodes, hashrefs or ids.
sub can_read_node_as
{
  my ($this, $node, $user) = @_;
  my $N = blessed($node) ? $node : $this->node_by_id(ref($node) ? $node->{node_id} : $node);
  my $U = blessed($user) ? $user : $this->node_by_id(ref($user) ? $user->{node_id} : $user);
  return 0 unless $N && $U;
  return $N->can_read_node($U) ? 1 : 0;
}

sub node_json_reference
{
  my ($this, $node_id) = @_;

  my $node = $this->{db}->getNodeById($node_id);

  if($node)
  {
    return {"node_id" => int($node->{node_id}), "title" => $node->{title}, "type" => $node->{type}->{title}};
  }else{
    return {"node_id" => int(0), "title" => "(unknown)", "type" => "(unknown)"};
  }
}

# These two are wrapper functions to get us to a state where eventually NodeBase will return an object. Once that is the case these
# can be made passthroughs
#
sub node_by_name
{
  my ($this, $title, $type) = @_;

  return unless defined($title) and defined($type);
  return unless $title ne "" and $type ne "";

  my $node = $this->{db}->getNode($title, $type);

  return unless $node;
  return $this->get_blessed_node($node);
}

sub node_by_id
{
  my ($this, $id) = @_;
  my $node = $this->{db}->getNodeById($id);

  # getNodeById echoes back the magic sentinels -- e.g. getNodeById(-1) returns
  # the scalar -1 (the superuser sentinel), not a node hashref. Anything that
  # isn't a real node hashref resolves to nothing here so callers get a clean
  # "no such node" instead of a strict-refs die downstream (#4142 bookmark path).
  unless (ref($node) eq 'HASH') {
    Everything::Log->dev("node_by_id: getNodeById returned no node hashref for id " . ($id // 'undef'));
    return;
  }
  return $this->get_blessed_node($node);
}

sub get_blessed_node
{
  my ($this, $node) = @_;

  # Only real node hashrefs can be blessed. Guard against the getNodeById
  # sentinels (-1 superuser, etc.) and any other non-hashref reaching here
  # directly, which would otherwise die under strict refs (#4142).
  unless (ref($node) eq 'HASH') {
    Everything::Log->dev("get_blessed_node: called with non-hashref node (" . (defined($node) ? "'$node'" : 'undef') . ")");
    return;
  }

  # Ensure node has a valid type before looking up the class
  my $type_ref = ref($node->{type});
  my $type_title;

  if ($type_ref eq 'HASH') {
    $type_title = $node->{type}->{title};
  }

  # Handle self-referential nodetypes (node 1 where type_nodetype == node_id)
  # In this case, the type field might be the same hashref as the node itself
  if (!$type_title && $node->{type_nodetype} && $node->{type_nodetype} == $node->{node_id}) {
    # This node IS its own type (e.g., nodetype nodetype)
    $type_title = $node->{title};
  }

  unless ($type_title) {
    Everything::Log->dev("get_blessed_node: node $node->{node_id} has no type or type title (type_ref=$type_ref)");
    return;
  }

  if(my $class = $Everything::FACTORY->{node}->available($type_title))
  {
    return $class->new($node);
  }

  Everything::Log->dev("get_blessed_node: no class available for type '$type_title' (node $node->{node_id})");
  return;
}

sub plugin_table
{
  my ($this, $plugin_type) = @_;

  my $plugins = {};
  foreach my $plugin (@{$Everything::FACTORY->{lc($plugin_type)}->all})
  {
    $plugins->{$plugin} = $Everything::FACTORY->{lc($plugin_type)}->available($plugin)->new();
  }
  return $plugins;
}

1;
