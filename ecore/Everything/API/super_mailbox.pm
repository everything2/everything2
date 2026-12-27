package Everything::API::super_mailbox;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::super_mailbox - how many messages wait in the 'bot and support mailboxes

=head1 DESCRIPTION

  GET /api/super_mailbox

The C<bot inboxes> setting names each 'bot and the usergroup that may read its messages. Members of
that group see its count, editors see them all, and anyone with none to see is refused.

=cut

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $USER = $REQUEST->user->NODEDATA;

    my $setting = $DB->getNode('bot inboxes', 'setting')
        or return [$self->HTTP_OK, { success => 0, error => 'Configuration error: bot inboxes setting not found' }];
    my $group_for = $self->APP->getVars($setting);

    my @bots;
    foreach my $name (sort { lc($a) cmp lc($b) } keys %$group_for) {
        next unless $REQUEST->user->is_editor || $DB->isApproved($USER, $DB->getNode($group_for->{$name}, 'usergroup'));
        my $bot = $DB->getNode($name, 'user') or next;
        push @bots, {
            username      => $name,
            user_id       => int($bot->{node_id}),
            message_count => int($DB->sqlSelect('COUNT(*)', 'message', "for_user=$bot->{node_id}")),
        };
    }

    return [$self->HTTP_OK, { success => 0, error => 'Restricted area. You are not allowed in here. Leave now or suffer the consequences.' }]
        unless @bots;

    return [$self->HTTP_OK, { success => 1, bots => \@bots }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
