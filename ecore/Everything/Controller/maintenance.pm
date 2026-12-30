use Object::Pad;

class Everything::Controller::maintenance :isa(Everything::Controller) :does(Everything::Security::StaffOrDeveloper);

use namespace::autoclean;

# Maintenance Controller
#
# Handles display and editing of maintenance nodes.
# Maintenance nodes define automated operations on node types
# (create, update, delete operations).

sub display
{
  my ($self, $REQUEST, $node) = @_;

  my $user = $REQUEST->user;
  my $APP = $REQUEST->APP;
  my $node_data = $node->NODEDATA;

  my $permission = $self->check_permission($REQUEST, $node);
  return $self->refuse($REQUEST, $permission) unless $permission->allowed;

  # Get the nodetype this maintenance operates on
  my $maintain_nodetype_title;
  if ($node_data->{maintain_nodetype}) {
    # node_by_id gives a blessed node: its fields are behind methods, not hash keys (#4763)
    my $nodetype_node = $APP->node_by_id($node_data->{maintain_nodetype});
    $maintain_nodetype_title = $nodetype_node->title if $nodetype_node;
  }

  # Get code preview (first 2000 chars)
  my $code_preview;
  if ($node_data->{code}) {
    $code_preview = length($node_data->{code}) > 2000
      ? substr($node_data->{code}, 0, 2000) . "\n... (truncated)"
      : $node_data->{code};
  }

  # "writeup maintenance update" and the like: the code is a method of the type's class now
  my ($type, $event) = $node->title =~ /\A(\w+) maintenance (create|update|delete)\z/;
  my $class = $type && $Everything::FACTORY->{node}->available($type);
  my $method = $event && { create => 'on_insert', update => 'on_save', delete => 'on_delete' }->{$event};

  # Build user data
  my $user_data = {
    node_id   => $user->node_id,
    title     => $user->title,
    is_guest  => $user->is_guest  ? 1 : 0,
    is_editor => $user->is_editor ? 1 : 0
  };

  # Build source map for maintenance
  my $source_map = {
    githubRepo => 'https://github.com/everything2/everything2',
    branch     => 'master',
    commitHash => $self->APP->{conf}->last_commit || 'master',
    components => [
      {
        type        => 'controller',
        name        => 'Everything::Controller::maintenance',
        path        => 'ecore/Everything/Controller/maintenance.pm',
        description => 'Controller for maintenance display'
      },
      {
        type        => 'react_document',
        name        => 'Maintenance',
        path        => 'react/components/Documents/Maintenance.js',
        description => 'React document component for maintenance display'
      }
    ]
  };

  if ($class) {
    push @{$source_map->{components}}, {
      type        => 'node_class',
      name        => $class,
      path        => "ecore/Everything/Node/$type.pm",
      description => "Its code ($method)"
    };
  }

  # Build contentData for React
  my $content_data = {
    type => 'maintenance',
    maintenance => {
      node_id => $node_data->{node_id},
      title => $node_data->{title},
      type => 'maintenance',
      type_nodetype => $node_data->{type_nodetype},
      maintain_nodetype => $node_data->{maintain_nodetype},
      maintain_nodetype_title => $maintain_nodetype_title,
      maintaintype => $node_data->{maintaintype},
      code_preview => $code_preview,
      is_delegated => $class ? 1 : 0,
      createtime => $node_data->{createtime}
    },
    user      => $user_data,
    sourceMap => $source_map
  };

  return $self->render_react_page($REQUEST, $node, $content_data);
}

1;
