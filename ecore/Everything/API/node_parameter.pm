use Object::Pad;

class Everything::API::node_parameter :isa(Everything::API);

use namespace::autoclean;
use Encode qw(decode_utf8);
use JSON;
use Everything::Parameters;

=head1 Everything::API::node_parameter

RESTful API for editing node parameters (admin/editor only).

This API enables programmatic access to the node parameter system,
replacing the legacy node_parameter_editor document form submissions.

=head2 Endpoints

GET  /api/node_parameter?node_id=123    - Get parameters for a node
POST /api/node_parameter/set            - Set/update a parameter
POST /api/node_parameter/delete         - Delete a parameter

=cut

sub routes {
    return {
        "/"      => "get",
        "set"    => "set_param",
        "delete" => "delete_param"
    };
}

sub get {
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user;

    # Security: administrators only (parity with the node_parameter_editor page oracle)
    unless ($USER->is_admin) {
        return [$self->HTTP_OK, { success => 0, error => 'Access denied. Administrators only.' }];
    }

    my $query = $REQUEST->cgi;

    my $node_id = $query->param('node_id');

    unless ($node_id) {
        return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
    }

    my $node = $self->APP->node_by_id($node_id);
    unless ($node) {
        return [$self->HTTP_OK, { success => 0, error => "No such node: $node_id" }];
    }

    my $type      = $node->type->title;
    my $available = Everything::Parameters->for_type($type);
    my $current   = $self->DB->getNodeParams($node->node_id) || {};

    return [$self->HTTP_OK, {
        success => 1,
        node => {
            node_id => int($node->node_id),
            title   => $node->title,
            type    => $type
        },
        available_parameters => [ map { { name => $_, description => $available->{$_}, type => 'string' } } sort keys %$available ],
        current_parameters   => [ map { { name => $_, value => $current->{$_} } } sort keys %$current ]
    }];
}

=head2 set_param

POST /api/node_parameter/set
Body: { node_id: 123, param_name: "foo", param_value: "bar" }

Sets or updates a parameter on the specified node.

=cut

sub set_param {
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user;

    # Security: administrators only (parity with the node_parameter_editor page oracle)
    unless ($USER->is_admin) {
        return [$self->HTTP_OK, { success => 0, error => 'Access denied. Administrators only.' }];
    }

    # Parse JSON body - do NOT decode_utf8 before decode_json
    my $postdata = $REQUEST->POSTDATA || '{}';

    my $data;
    my $eval_success = eval { $data = JSON::decode_json($postdata); 1; };
    unless ($eval_success) {
        return [$self->HTTP_OK, { success => 0, error => 'Invalid JSON in request body' }];
    }

    my $node_id     = $data->{node_id};
    my $param_name  = $data->{param_name};
    my $param_value = $data->{param_value};

    unless ($node_id) {
        return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
    }

    unless ($param_name) {
        return [$self->HTTP_OK, { success => 0, error => 'param_name is required' }];
    }

    # Allow empty string but not undef
    unless (defined $param_value) {
        return [$self->HTTP_OK, { success => 0, error => 'param_value is required' }];
    }

    my $node = $self->APP->node_by_id($node_id);
    unless ($node) {
        return [$self->HTTP_OK, { success => 0, error => "No such node: $node_id" }];
    }

    # Validate that this parameter is valid for this node type
    my $type = $node->type->title;
    unless (exists Everything::Parameters->for_type($type)->{$param_name}) {
        return [$self->HTTP_OK, {
            success => 0,
            error   => "Parameter '$param_name' is not valid for node type '$type'"
        }];
    }

    unless ($node->set_parameter($param_name, $param_value, $USER)) {
        return [$self->HTTP_OK, { success => 0, error => "Parameter '$param_name' can't be '$param_value'" }];
    }

    return [$self->HTTP_OK, {
        success     => 1,
        action      => 'set',
        node_id     => int($node->node_id),
        param_name  => $param_name,
        param_value => $param_value
    }];
}

=head2 delete_param

POST /api/node_parameter/delete
Body: { node_id: 123, param_name: "foo" }

Deletes a parameter from the specified node.

=cut

sub delete_param {
    my ($self, $REQUEST) = @_;

    my $USER = $REQUEST->user;

    # Security: administrators only (parity with the node_parameter_editor page oracle)
    unless ($USER->is_admin) {
        return [$self->HTTP_OK, { success => 0, error => 'Access denied. Administrators only.' }];
    }

    # Parse JSON body - do NOT decode_utf8 before decode_json
    my $postdata = $REQUEST->POSTDATA || '{}';

    my $data;
    my $eval_success = eval { $data = JSON::decode_json($postdata); 1; };
    unless ($eval_success) {
        return [$self->HTTP_OK, { success => 0, error => 'Invalid JSON in request body' }];
    }

    my $node_id    = $data->{node_id};
    my $param_name = $data->{param_name};

    unless ($node_id) {
        return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
    }

    unless ($param_name) {
        return [$self->HTTP_OK, { success => 0, error => 'param_name is required' }];
    }

    my $node = $self->APP->node_by_id($node_id);
    unless ($node) {
        return [$self->HTTP_OK, { success => 0, error => "No such node: $node_id" }];
    }

    # Validate that this parameter is valid for this node type
    my $type = $node->type->title;
    unless (exists Everything::Parameters->for_type($type)->{$param_name}) {
        return [$self->HTTP_OK, {
            success => 0,
            error   => "Parameter '$param_name' is not valid for node type '$type'"
        }];
    }

    $node->remove_parameter($param_name, $USER);

    return [$self->HTTP_OK, {
        success    => 1,
        action     => 'deleted',
        node_id    => int($node->node_id),
        param_name => $param_name
    }];
}


1;

=head1 SEE ALSO

L<Everything::API>

=cut
