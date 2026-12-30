package Everything::Application;
use strict;
use warnings;

use Everything;
use Everything::Log;

=head1 NAME

Everything::Application - node objects, by id, by title or from a row

=head1 DESCRIPTION

C<$APP>, or C<< $self->APP >> in anything that uses Everything::Globals. It once held nearly everything the site
does; that's in the class of the node it's about now, or in one of its own (docs/orm-migration-plan.md has the
list). This is what's left until NodeBase gives objects itself.

=head1 METHODS

=head2 node_by_id($id), node_by_name($title, $type)

The node's object, or nothing if there's no such node.

=cut

sub new
{
  my ($class, $db, $conf) = @_;
  return bless { db => $db, conf => $conf }, $class;
}

sub node_by_id
{
  my ($this, $id) = @_;
  my $node = $this->{db}->getNodeById($id);

  # getNodeById echoes back the magic sentinels -- e.g. getNodeById(-1) returns
  # the scalar -1 (the superuser sentinel), not a node hashref. Anything that
  # isn't a real node hashref resolves to nothing here so callers get a clean
  # "no such node" instead of a strict-refs die downstream (#4142 bookmark path).
  unless (ref $node eq 'HASH') {
    Everything::Log->dev("node_by_id: getNodeById returned no node hashref for id " . ($id // 'undef'));
    return;
  }
  return $this->get_blessed_node($node);
}

sub node_by_name
{
  my ($this, $title, $type) = @_;
  return unless defined $title && $title ne '' && defined $type && $type ne '';
  my $node = $this->{db}->getNode($title, $type) or return;
  return $this->get_blessed_node($node);
}

=head2 get_blessed_node(\%row)

The object for a row. It works on that row, so a change to one shows in the other.

=cut

sub get_blessed_node
{
  my ($this, $node) = @_;

  # Only real node hashrefs can be blessed. Guard against the getNodeById
  # sentinels (-1 superuser, etc.) and any other non-hashref reaching here
  # directly, which would otherwise die under strict refs (#4142).
  unless (ref $node eq 'HASH') {
    Everything::Log->dev("get_blessed_node: called with non-hashref node (" . (defined $node ? "'$node'" : 'undef') . ")");
    return;
  }

  my $type_title = ref $node->{type} eq 'HASH' ? $node->{type}{title} : undef;
  # The nodetype nodetype is its own type
  $type_title ||= $node->{title} if $node->{type_nodetype} && $node->{type_nodetype} == $node->{node_id};

  unless ($type_title) {
    Everything::Log->dev("get_blessed_node: node $node->{node_id} has no type or type title (type_ref=" . ref($node->{type}) . ")");
    return;
  }

  my $class = $Everything::FACTORY->{node}->available($type_title);
  return $class->new($node) if $class;

  Everything::Log->dev("get_blessed_node: no class available for type '$type_title' (node $node->{node_id})");
  return;
}

1;
