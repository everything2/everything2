package Everything::API::writeuptypes;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 Everything::API::writeuptypes

API for retrieving available writeup types.

=cut

sub routes {
    return {
        "/" => "list"
    };
}

=head2 list

Get all available writeup types.

GET /api/writeuptypes

Returns array of writeuptypes with node_id and title.

C<hide_by_default> is whether the publish form's "hide from New Writeups" box starts ticked: 1 if
the member chose "Hide your new writeups by default" in Settings, or if C<?draft_id=N> is their
own draft and it was a writeup before (it has votes, or came back from Node Heaven).

=cut

sub list {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;

    my $writeuptype_nodetype = $DB->getType('writeuptype');
    return [$self->HTTP_OK, { success => 0, error => 'writeuptype nodetype not found' }]
        unless $writeuptype_nodetype;

    my $rows = $DB->{dbh}->selectall_arrayref(
        q|SELECT node_id, title FROM node
          WHERE type_nodetype = ?
          ORDER BY title|,
        { Slice => {} },
        $writeuptype_nodetype->{node_id}
    );

    my @writeuptypes = map {
        { node_id => $_->{node_id}, title => $_->{title} }
    } @{$rows || []};

    return [$self->HTTP_OK, {
        success => 1,
        writeuptypes => \@writeuptypes,
        hide_by_default => $self->_hide_by_default($REQUEST)
    }];
}

sub _hide_by_default {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return 0 if !$user || $user->is_guest;
    return 1 if ($user->VARS || {})->{HideNewWriteups};

    my $draft_id = $self->as_id($REQUEST->param('draft_id')) or return 0;
    my $draft    = $self->DB->getNodeById($draft_id);
    return 0 unless $draft && $draft->{type}{title} eq 'draft' && $draft->{author_user} == $user->node_id;
    return $self->APP->draft_was_published($draft_id);
}

__PACKAGE__->meta->make_immutable;

1;
