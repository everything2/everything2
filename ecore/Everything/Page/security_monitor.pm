package Everything::Page::security_monitor;

use Moose;
extends 'Everything::Page';

use Everything::SecurityLog qw(SECLOG_FAILED_SIGNIN SECLOG_EMAIL_CHANGE);

=head1 NAME

Everything::Page::security_monitor - Security audit log viewer

=head1 DESCRIPTION

Editor tool for viewing security-related actions across the site.
Shows categorized logs for various security events like kills, suspensions,
blessings, account lockings, etc. Failed sign-ins (the address tried, against an
account) are for admins only.

=cut

sub buildReactData {
    my ($self, $REQUEST) = @_;

    my $APP  = $self->APP;
    my $USER = $REQUEST->user;
    # URL params via the transport-agnostic accessor ($REQUEST->param delegates to the Plack
    # query object) so the pagestate API path parses them identically. (routing-epoch sweep T2 -- #4496.)

    # Editors and admins: an oppressor_superdoc since 2012 (#4874)
    unless ($APP->isEditor($USER->NODEDATA)) {
        return {
            type  => 'security_monitor',
            error => 'This page is restricted to editors.'
        };
    }

    my $node_id = $REQUEST->node->node_id;

    # Categories come from the Everything::SecurityLog enum, counted by
    # seclog_event (#4272 phase 4) -- no node lookups, so retiring opcode nodes
    # can never make a category vanish. Show only non-empty ones, by label.
    # Failed sign-ins record the address tried against an account, and email changes a
    # member's email domains (#4907): admins only.
    my %admin_only = $APP->isAdmin($USER->NODEDATA) ? () : (SECLOG_FAILED_SIGNIN, 1, SECLOG_EMAIL_CHANGE, 1);

    my @categories =
        sort { $a->{name} cmp $b->{name} }
        grep { $_->{count} > 0 && !$admin_only{ $_->{event_id} } }
        @{ $APP->seclog_event_counts };

    my $result = {
        type       => 'security_monitor',
        node_id    => int($node_id),
        categories => [
            map { {
                id    => $_->{event_id},
                name  => $_->{name},
                group => $_->{group},
                count => $_->{count},
            } } @categories
        ],
    };

    # Drill-in: sectype is now an EVENT id (0..N), not a node id. Entries come
    # back keyed off seclog_event, with the affected node from seclog_subject.
    my $sectype = $REQUEST->param('sectype');
    if (defined $sectype && $sectype =~ /^\d+$/ && !$admin_only{$sectype}) {
        my $startat = $REQUEST->param('startat') || 0;
        $startat =~ s/[^0-9]//g;
        $startat = int($startat);

        my $page = $APP->seclog_entries($sectype, $startat, 50);

        $result->{viewing_type} = int($sectype);
        $result->{entries}      = $page->{entries};
        $result->{startat}      = $startat;
        $result->{total}        = $page->{total};
        $result->{page_size}    = 50;
    }

    return $result;
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>

=cut
