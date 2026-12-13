package Everything::Controller::nodetype;

use Moose;
extends 'Everything::Controller';
with 'Everything::Controller::Role::BasicEdit';

# Controller for nodetype nodes
# Migrated from Everything::Delegation::htmlpage::nodetype_display_page

sub display {
    my ( $self, $REQUEST, $node ) = @_;

    my $user      = $REQUEST->user;
    my $node_data = $node->NODEDATA;

    # Get nodetype data
    my $nodetype_data = $node->json_display($user);

    # Get SQL tables
    my $sql_tables = [];
    if ( $node_data->{sqltable} ) {
        my @table_names = split /,/, $node_data->{sqltable};
        foreach my $table_name (@table_names) {
            my $table_node = $self->DB->getNode( $table_name, 'dbtable' );
            if ($table_node) {
                push @$sql_tables,
                  {
                    node_id => $table_node->{node_id},
                    title   => $table_node->{title}
                  };
            }
        }
    }

    # Get extends nodetype
    my $extends_nodetype;
    if ( $node_data->{extends_nodetype} ) {
        my $extends_node =
          $self->APP->node_by_id( $node_data->{extends_nodetype} );
        if ($extends_node) {
            $extends_nodetype = $extends_node->json_reference;
        }
    }

    # htmlpages retired (#4361) -- nodetypes no longer have display/edit htmlpages.
    my $pages_data = [];

    # Get active maintenances
    my @maintenance_nodes = $self->DB->getNodeWhere(
        { maintain_nodetype => $node->node_id },
        $self->DB->getType('maintenance')
    );
    my $maintenances = [];
    foreach my $maint (@maintenance_nodes) {
        push @$maintenances,
          {
            node_id => $maint->{node_id},
            title   => $maint->{title}
          };
    }

    # Get group lists for readers, writers, deleters
    my $readers  = $self->_permission( $node_data, 'readers_user' );
    my $writers  = $self->_permission( $node_data, 'writers_user' );
    my $deleters = $self->_permission( $node_data, 'deleters_user' );

    # Build user data
    my $user_data = {
        node_id   => $user->node_id,
        title     => $user->title,
        is_guest  => $user->is_guest  ? 1 : 0,
        is_editor => $user->is_editor ? 1 : 0
    };

    # Build source map for nodetype (shows Everything::Node::$nodetype class)
    my $nodetype_name = $node->title;
    my $source_map    = {
        githubRepo => 'https://github.com/everything2/everything2',
        branch     => 'master',
        commitHash => $self->APP->{conf}->last_commit || 'master',
        components => [
            {
                type        => 'node_class',
                name        => "Everything::Node::$nodetype_name",
                path        => "ecore/Everything/Node/$nodetype_name.pm",
                description => 'Node class implementation'
            },
            {
                type        => 'controller',
                name        => 'Everything::Controller::nodetype',
                path        => 'ecore/Everything/Controller/nodetype.pm',
                description => 'Controller for nodetype display'
            },
            {
                type        => 'react_component',
                name        => 'Nodetype',
                path        => 'react/components/Documents/Nodetype.js',
                description => 'React component for nodetype display'
            }
        ]
    };

    # Add SQL tables to source map if they exist
    if ( $node_data->{sqltable} ) {
        my @table_names = split /,/, $node_data->{sqltable};
        foreach my $table_name (@table_names) {
            push @{ $source_map->{components} },
              {
                type        => 'database_table',
                name        => $table_name,
                path        => "nodepack/dbtable/$table_name.xml",
                description => "Node type table: $table_name"
              };
        }
    }

    # Build contentData for React
    my $content_data = {
        type     => 'nodetype',
        nodetype => {
            %$nodetype_data,
            sql_tables       => $sql_tables,
            extends_nodetype => $extends_nodetype,
            pages            => $pages_data,
            maintenances     => $maintenances,
            readers          => $readers,
            writers          => $writers,
            deleters         => $deleters,
            restrictdupes    => $node_data->{restrictdupes} || 0,
            verify_edits     => $node_data->{verify_edits}  || 0
        },
        user      => $user_data,
        sourceMap => $source_map
    };

    # Set node on REQUEST for buildNodeInfoStructure
    $REQUEST->node($node);

    # Build e2 data structure
    my $e2 =
      $self->APP->buildNodeInfoStructure( $node_data, $REQUEST->user->NODEDATA,
        $REQUEST->user->VARS, $REQUEST->cgi, $REQUEST );

    # Override contentData with our directly-built data
    $e2->{contentData}   = $content_data;
    $e2->{reactPageMode} = \1;

    # Use react_page layout (includes sidebar/header/footer)
    my $html = $self->layout(
        '/pages/react_page',
        e2      => $e2,
        REQUEST => $REQUEST,
        node    => $node
    );
    return [ $self->HTTP_OK, $html ];
}

# Helper to get group members
# Who a permission field (readers_user / writers_user / deleters_user) names, as the original
# listgroup htmlcode showed it: the group (or user) itself and, for a group, its direct members.
# -1 means "same as the parent type"; the derived type (getType) carries the inherited value,
# which is what the permission checks use. 0, or a node that no longer exists, is no one.
sub _permission {
    my ( $self, $node, $field_name ) = @_;
    my $DB = $self->DB;

    # Read the stored value: once getType has derived and cached a type, its cached copy holds
    # the parent's value in place of -1, so the node data can't say whether it was inherited.
    my $stored = $DB->sqlSelect( $field_name, 'nodetype', 'nodetype_id=' . int( $node->{node_id} ) );
    my $value     = $stored // $node->{$field_name} // 0;
    my $inherited = ( $value eq '-1' ) ? 1 : 0;
    if ($inherited) {
        my $derived = $DB->getType( $node->{node_id} );
        $value = $derived ? ( $derived->{$field_name} // 0 ) : 0;
    }

    my $permission = { inherited => $inherited, group => undef, members => [] };
    return $permission unless $value && $value > 0;

    my $group = $DB->getNodeById($value);
    return $permission unless $group && ref $group->{type} eq 'HASH';

    $permission->{group} = _reference($group);
    foreach my $member_id ( @{ $group->{group} || [] } ) {
        my $member = $DB->getNodeById( $member_id, 'light' );
        push @{ $permission->{members} }, _reference($member)
          if $member && ref $member->{type} eq 'HASH';
    }

    return $permission;
}

sub _reference {
    my ($node) = @_;
    return {
        node_id => int( $node->{node_id} ),
        title   => $node->{title},
        type    => $node->{type}{title}
    };
}

__PACKAGE__->meta->make_immutable();
1;
