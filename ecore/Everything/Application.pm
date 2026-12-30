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

#############################################################################
#	Sub
#		escape
#
#	Purpose
#		This encodes characters that may interfere with HTML/perl/sql
#		into a hex number preceeded by a '%'.  This is the standard HTML
#		thing to do when uncoding URLs.
#
#	Parameters
#		$esc - the string to encode.
#
#	Returns
#		Then escaped string
#
sub escape
{
	my ($this) = shift;
	my ($esc) = @_;

	# Two hex digits is all getVarHashFromStringFast reads back, so a character that needs more
	# (a curly quote, a dash, an emoji) stays as it is, as letters in other alphabets always have
	$esc =~ s/(\W)/ord($1) < 256 ? sprintf("%%%02x",ord($1)) : $1/ge;
	
	return $esc;
}

sub getVarHashFromStringFast
{
	my $this = shift;
	my $varString = shift;

	# Return empty hash if varString is undefined or empty
	return () unless defined($varString) && length($varString) > 0;

	my @parts = split(/[=&]/, $varString);

	# If odd number of elements (malformed string), discard the last orphan element
	# This handles cases like "key1=value1&key2" by keeping key1=value1 and discarding key2
	pop @parts if (@parts % 2 != 0);

	my %vars = @parts;
	foreach (keys %vars) {
		# Set undefined values to empty string (handles "&var=&var2=1" -> var='', var2='1')
		$vars{$_} = '' unless defined($vars{$_});
		$vars{$_} =~ tr/+/ /;
		$vars{$_} =~ s/\%(..)/chr(hex($1))/ge;
		if ($vars{$_} eq ' ') { $vars{$_} = ""; }
	}
	return %vars;
}

sub getVarStringFromHash
{
	my $this = shift;

	# Work on a copy: the caller's hash is usually still in use (a node's VARS, a request's
	# $VARS), and the blank-to-space step below would turn every false setting in it into " ",
	# which Perl reads as true for the rest of the request (#4751).
	my $varHash = { %{ shift() || {} } };

	# Clean out the keys that have do not have a value.
	foreach (keys %$varHash) {
		# Remove deleted value so they aren't saved
		if (!defined $$varHash{$_}) {
			delete $$varHash{$_};
		}
		# But set blank strings to a single space so
		#  they aren't lost.
		$$varHash{$_} = " " unless $$varHash{$_};
	}
	
	my $varStr =
		join("&", map { $_."=".$this->escape($$varHash{$_}) } (sort keys %$varHash) );
	return $varStr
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

sub getVars
{
  my ($this, $N) = @_;
  # A node object's row is its NODEDATA, so read that
  # (as getId does); otherwise every blessed node came back with no vars (#4765).
  $N = $N->NODEDATA if blessed($N) && $N->isa('Everything::Node');
  $this->{db}->getRef($N);
  return if ($N == -1);
  return unless $N;
	
  unless (exists $N->{vars}) {
    Everything::Log->to_file("getVars: 'vars' field does not exist for node ".($this->{db}->getId($N) // '(unknown)')." -- perhaps it doesn't join on the settings table?\n");
  }

  my %vars = ();
  return {} unless ($N->{vars});

  %vars = $this->getVarHashFromStringFast($N->{vars});
  return \%vars;
}


# TODO: Process to autoclean messages from deleted users and groups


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
