package Everything::Controller::achievement;

use Moose;
extends 'Everything::Controller';

# Controller for achievement nodes
# System nodes that display achievement info and the rule that earns it
# Edit is the base controller's: basicedit

use Everything::Achievements;

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $NODE = $node->NODEDATA;

    # Build user data
    my $user_data = {
        node_id      => $user->node_id,
        title        => $user->title,
        is_guest     => $user->is_guest     ? 1 : 0,
        is_editor    => $user->is_editor    ? 1 : 0,
        is_developer => $user->is_developer ? 1 : 0,
        is_admin     => $user->is_admin     ? 1 : 0
    };

    # Build source map for developers
    my $source_map = {
        githubRepo => 'https://github.com/everything2/everything2',
        branch     => 'master',
        commitHash => $self->APP->{conf}->last_commit || 'master',
        components => [
            {
                type        => 'controller',
                name        => 'Everything::Controller::achievement',
                path        => 'ecore/Everything/Controller/achievement.pm',
                description => 'Controller for achievement display'
            },
            {
                type        => 'module',
                name        => 'Everything::Achievements',
                path        => 'ecore/Everything/Achievements.pm',
                description => 'What earns each achievement, and the check that awards it'
            },
            {
                type        => 'react_document',
                name        => 'Achievement',
                path        => 'react/components/Documents/Achievement.js',
                description => 'React document component for achievement display'
            }
        ]
    };

    # Build contentData for React
    my $content_data = {
        type        => 'achievement',
        achievement => {
            node_id                    => $NODE->{node_id},
            title                      => $NODE->{title},
            type                       => 'achievement',
            display                    => $NODE->{display},
            achievement_type           => $NODE->{achievement_type},
            subtype                    => $NODE->{subtype},
            achievement_still_available => $NODE->{achievement_still_available} ? 1 : 0,
            rule                       => Everything::Achievements->describe($NODE->{title}),
            createtime                 => $NODE->{createtime}
        },
        user      => $user_data,
        sourceMap => $source_map
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

__PACKAGE__->meta->make_immutable();
1;
