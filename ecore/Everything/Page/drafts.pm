package Everything::Page::drafts;

use Moose;
extends 'Everything::Page';

# Needs a signed-in member: guests go to the login page and come back after signing in (#4895).
with 'Everything::Security::NoGuest';

sub buildReactData {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    my $APP = $self->APP;
    my $DB = $self->DB;

    # Get the approved HTML tags from settings
    my $approved_tags = $APP->node_by_name('approved html tags', 'setting')->VARS || {};
    my @tags = sort keys %$approved_tags;

    # Open to all logged-in users
    my $can_access = $user && !$user->is_guest ? 1 : 0;

    # Get user's drafts if logged in (initial page load - first 20)
    my @drafts;
    my $pagination = { offset => 0, limit => 20, total => 0, has_more => 0 };

    if ($can_access) {
        my $draft_type = $DB->getType('draft');
        my $draft_type_id = $draft_type->{node_id};

        my $user_id = $user->node_id;

        # Get total count
        my $total = $DB->{dbh}->selectrow_array(
            'SELECT COUNT(*) FROM node WHERE author_user = ? AND type_nodetype = ?',
            {}, $user_id, $draft_type_id
        ) || 0;

        my $sql = q|
            SELECT node.node_id, node.title, node.createtime,
                   draft.publication_status, draft.collaborators,
                   ps.title AS status_title,
                   document.doctext
            FROM node
            JOIN draft ON draft.draft_id = node.node_id
            JOIN document ON document.document_id = node.node_id
            LEFT JOIN node AS ps ON ps.node_id = draft.publication_status
            WHERE node.author_user = ?
            AND node.type_nodetype = ?
            ORDER BY node.createtime DESC
            LIMIT 20
        |;

        my $sth = $DB->{dbh}->prepare($sql);
        $sth->execute($user_id, $draft_type_id);

        while (my $row = $sth->fetchrow_hashref) {
            push @drafts, {
                node_id => $row->{node_id},
                title => $row->{title},
                createtime => $row->{createtime},
                status => $row->{status_title} || 'unknown',
                collaborators => $row->{collaborators} // '',
                doctext => $row->{doctext} || ''
            };
        }

        # Set pagination metadata
        $pagination = {
            offset => 0,
            limit => 20,
            total => $total,
            has_more => (20 < $total) ? 1 : 0
        };
    }

    # Get available publication statuses for the dropdown
    my @statuses;
    for my $status_name (qw(private shared findable review)) {
        my $status = $DB->getNode($status_name, 'publication_status');
        if ($status) {
            push @statuses, {
                id => $status->{node_id},
                name => $status->{title}
            };
        }
    }

    # Get user preference for raw HTML editing mode
    my $prefer_raw_html = 0;
    if ($can_access) {
        $prefer_raw_html = $user->VARS->{tiptap_editor_raw} ? 1 : 0;
    }

    return {
        type => 'drafts',
        approvedTags => \@tags,
        canAccess => $can_access,
        drafts => \@drafts,
        pagination => $pagination,
        statuses => \@statuses,
        preferRawHtml => $prefer_raw_html
    };
}

__PACKAGE__->meta->make_immutable;

1;
