package Everything::Controller::mail;

use Moose;
extends 'Everything::Controller';

# Controller for mail nodes
# Migrated from Everything::Delegation::htmlpage::mail_display_page

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;

    # Get mail-specific data
    my $from_address = $node->NODEDATA->{from_address} // '';
    my $doctext = $node->doctext // '';

    # Get recipient (author_user is the "To" field for mail)
    my $recipient_id = $node->author_user;
    my $recipient = $recipient_id ? $self->DB->getNodeById($recipient_id) : undef;

    # Determine if user can edit this mail
    my $can_edit = 0;
    if (!$user->is_guest && $self->APP->isAdmin($user->NODEDATA)) {
        $can_edit = 1;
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
        type => 'mail',
        mail => {
            node_id => $node->node_id,
            title => $node->title,
            doctext => $doctext,
            from_address => $from_address,
            recipient => $recipient ? {
                node_id => int($recipient->{node_id}),
                title => $recipient->{title},
            } : undef,
        },
        can_edit => $can_edit,
        user => $user_data,
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

__PACKAGE__->meta->make_immutable();
1;
