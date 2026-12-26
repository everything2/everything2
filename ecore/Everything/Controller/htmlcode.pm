package Everything::Controller::htmlcode;

use Moose;
extends 'Everything::Controller';

# Htmlcode Controller
#
# Handles display of htmlcode nodes (reusable Perl code snippets).
# Provides a detailed view of htmlcode configuration for developers.
#
# This replaces the legacy htmlcode_display_page and htmlcode_edit_page
# htmlpage functions.

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $node_data = $node->NODEDATA;

    # Get htmlcode data
    my $htmlcode_data = $node->json_display($user);

    # Preview of code for developers (first 500 chars)
    my $code_preview = $node_data->{code} ? substr($node_data->{code}, 0, 500) : '';
    $code_preview .= '...' if length($node_data->{code} || '') > 500;

    # Build user data
    my $user_data = {
        node_id   => $user->node_id,
        title     => $user->title,
        is_guest  => $user->is_guest  ? 1 : 0,
        is_editor => $user->is_editor ? 1 : 0
    };

    # Build source map for htmlcode
    my $source_map = {
        githubRepo => 'https://github.com/everything2/everything2',
        branch     => 'master',
        commitHash => $self->APP->{conf}->last_commit || 'master',
        components => [
            {
                type        => 'controller',
                name        => 'Everything::Controller::htmlcode',
                path        => 'ecore/Everything/Controller/htmlcode.pm',
                description => 'Controller for htmlcode display'
            },
            {
                type        => 'react_document',
                name        => 'Htmlcode',
                path        => 'react/components/Documents/Htmlcode.js',
                description => 'React document component for htmlcode display'
            }
        ]
    };

    # Build contentData for React
    my $content_data = {
        type     => 'htmlcode',
        htmlcode => {
            %$htmlcode_data,
            code_preview  => $code_preview,
            type_nodetype => $node_data->{type_nodetype}
        },
        user      => $user_data,
        sourceMap => $source_map
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

__PACKAGE__->meta->make_immutable;
1;
