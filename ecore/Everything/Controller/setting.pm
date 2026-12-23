package Everything::Controller::setting;

use Moose;
extends 'Everything::Controller';

# Controller for setting nodes
# Settings store key-value pairs in the vars field
# Only admins can view and edit settings

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $APP = $self->APP;

    # Only gods can view setting details
    unless ($APP->isAdmin($user->NODEDATA)) {
        return $self->refuse;
    }

    my $displaytype = $REQUEST->param('displaytype') // 'display';

    # Get vars for this setting
    my $vars = Everything::getVars($node->NODEDATA) || {};

    # Build sorted list of key-value pairs for display
    my @vars_list;
    foreach my $key (sort keys %$vars) {
        push @vars_list, {
            key => $key,
            value => $vars->{$key}
        };
    }

    # Build user data
    my $user_data = {
        node_id  => $user->node_id,
        title    => $user->title,
        is_guest => $user->is_guest ? 1 : 0,
        is_admin => $user->is_admin ? 1 : 0,
    };

    # Build contentData for React
    my $content_data = {
        type => 'setting',
        displaytype => $displaytype,
        setting => {
            node_id => $node->node_id,
            title => $node->title,
            vars => \@vars_list,
            vars_count => scalar(@vars_list),
        },
        user => $user_data,
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

sub edit {
    my ($self, $REQUEST, $node) = @_;

    # For edit mode, just set displaytype param and call display
    $REQUEST->param('displaytype', 'edit');
    return $self->display($REQUEST, $node);
}

__PACKAGE__->meta->make_immutable();
1;
