use Object::Pad;

class Everything::API::drafts :isa(Everything::API);

use namespace::autoclean;

use JSON;
use Encode qw(decode_utf8);
use Everything::Guard;
use Everything::Node::draft;

# The statuses an author can give a draft (removed, nuked and the rest are set by the site)
my @USER_STATUSES = qw(private shared findable public review);

=head1 NAME

Everything::API::drafts - Draft management API

=head1 DESCRIPTION

Handles draft CRUD operations for the E2 Editor Beta.

=head1 ENDPOINTS

=head2 GET /api/drafts

The viewer's own drafts, newest first (C<limit>, 20 unless said otherwise, and C<offset>).
C<prefer_raw_html> is whether they last edited as HTML.

=head2 GET /api/drafts/:id

Get a specific draft's content.

=head2 POST /api/drafts

Create a new draft. With C<parent_e2node> (a node id) it's attached to that e2node, which lists
it for whoever may read it.

=head2 PUT /api/drafts/:id

Update an existing draft (content, title, status, or collaborators). The author, or a
collaborator the draft lets edit it (content and title only). C<collaborators> is user and
usergroup names (or C<everybody>) between commas; an unknown name refuses the whole update.

=head2 POST /api/drafts/:id/publish

Publish a draft as a writeup. Converts the draft node to a writeup node,
adds it to the parent e2node's nodegroup, and updates all relevant tables.

Uses node locking on the e2node to prevent race conditions.

Refused (HTTP 200, success 0) when the draft has no text (C<empty_draft>) or its author already
has a writeup in the e2node (C<already_have_writeup>). The author gains 5 XP, except in a
maintenance e2node (which also keeps it out of New Writeups) or when publishing as another account.

Request body:
{
  "parent_e2node": 123,
  "wrtype_writeuptype": 456,
  "feedback_policy_id": 0 (optional),
  "notnew": 0 (optional, defaults to 0 - set to 1 to hide from New Writeups)
}

Returns 409 Conflict if e2node is locked by another operation.

=cut

sub routes {
    return {
        '/'                  => 'list_or_create',
        '/search'            => 'search_drafts',
        '/:id'               => 'get_or_update',
        '/:id/parent'        => 'set_parent_e2node(:id)',
        '/publishas_options' => 'publishas_options',
        '/:id/publish'       => 'publish_draft(:id)',
        '/:id/republish'     => 'republish_draft(:id)',
        '/:id/mark_reviewed' => 'mark_reviewed(:id)',
        '/preview'           => 'render_preview'
    };
}

sub list_or_create {
    my ( $self, $REQUEST ) = @_;

    my $method = lc( $REQUEST->request_method() );

    if ( $method eq 'get' ) {
        return $self->list_drafts($REQUEST);
    }
    elsif ( $method eq 'post' ) {
        return $self->create_draft($REQUEST);
    }

    return [
        $self->HTTP_OK,
        {
            success => 0,
            error   => 'method_not_allowed'
        }
    ];
}

sub get_or_update {
    my ( $self, $REQUEST, $id ) = @_;

    my $method = lc( $REQUEST->request_method() );

    if ( $method eq 'get' ) {
        return $self->get_draft( $REQUEST, $id );
    }
    elsif ( $method eq 'put' || $method eq 'post' ) {
        return $self->update_draft( $REQUEST, $id );
    }
    elsif ( $method eq 'delete' ) {
        return $self->delete_draft( $REQUEST, $id );
    }

    return [
        $self->HTTP_OK,
        {
            success => 0,
            error   => 'method_not_allowed'
        }
    ];
}

sub list_drafts {
    my ( $self, $REQUEST ) = @_;

    my $user_id = $REQUEST->user->node_id;
    my $DB      = $self->DB;

    # Get pagination parameters from query string
    my $limit  = $REQUEST->int_param('limit', 20);
    my $offset = $REQUEST->int_param('offset', 0);

    # Sanity checks
    $limit  = 20 if $limit < 1 || $limit > 100;
    $offset = 0  if $offset < 0;

    my $draft_type    = $DB->getType('draft');
    my $draft_type_id = $draft_type->{node_id};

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
        LIMIT ? OFFSET ?
    |;

    my $rows = $DB->{dbh}->selectall_arrayref( $sql, { Slice => {} },
        $user_id, $draft_type_id, $limit, $offset );

    # Transform rows to match expected format (status instead of status_title)
    my @drafts = map {
        {
            node_id    => int($_->{node_id}),
            title      => $_->{title},
            createtime => $_->{createtime},
            status     => $_->{status_title} || 'unknown',
            collaborators => $_->{collaborators} // '',
            doctext    => $_->{doctext}      || ''
        }
    } @$rows;

    # Get total count for pagination metadata
    my $total = $DB->{dbh}->selectrow_array(
        'SELECT COUNT(*) FROM node WHERE author_user = ? AND type_nodetype = ?',
        {}, $user_id, $draft_type_id
    );

    return [
        $self->HTTP_OK,
        {
            success    => 1,
            drafts     => \@drafts,
            prefer_raw_html => $REQUEST->user->VARS->{tiptap_editor_raw} ? 1 : 0,
            pagination => {
                limit    => $limit,
                offset   => $offset,
                total    => int($total || 0),
                has_more => ( $offset + $limit ) < ( $total || 0 )
            }
        }
    ];
}

=head2 GET /api/drafts/search

Search user's drafts by title or content.

Query parameters:
  q - Search query (required, min 2 characters)
  limit - Maximum results (default 20, max 50)
  other_user - Optional username to search another user's findable drafts

Returns drafts matching the query in title or doctext.

=cut

sub search_drafts {
    my ( $self, $REQUEST ) = @_;

    my $user    = $REQUEST->user;
    my $user_id = $user->node_id;
    my $DB      = $self->DB;
    my $APP     = $self->APP;

    # Check if viewing another user's drafts
    my $other_user_param = $REQUEST->param('other_user');
    my $target_user      = undef;
    my $viewing_other    = 0;

    if ($other_user_param) {
        $target_user = $DB->getNode( $other_user_param, 'user' );
        if ( $target_user && $target_user->{node_id} != $user_id ) {
            $viewing_other = 1;
        }
    }

    # Get search query
    my $query = $REQUEST->param('q') || '';
    $query =~ s/^\s+|\s+$//g;    # Trim whitespace

    # Require at least 2 characters
    if ( length($query) < 2 ) {
        return [
            $self->HTTP_OK,
            {
                success => 1,
                drafts  => [],
                message => 'Search query too short (minimum 2 characters)'
            }
        ];
    }

    # Limit results
    my $limit = $REQUEST->int_param('limit', 20);
    $limit = 20 if $limit < 1;
    $limit = 50 if $limit > 50;

    my $draft_type    = $DB->getType('draft');
    my $draft_type_id = $draft_type->{node_id};

    # Search in both title and doctext using LIKE
    # Escape special SQL LIKE characters in the query
    my $escaped_query = $query;
    $escaped_query =~ s/([%_\\])/\\$1/g;
    my $search_pattern = '%' . $escaped_query . '%';

    my @drafts;

    if ($viewing_other) {
        # Searching another user's drafts: only those the draft lets this user read
        my $target_user_id = $target_user->{node_id};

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
            AND (node.title LIKE ? OR document.doctext LIKE ?)
            ORDER BY node.createtime DESC
        |;

        my $rows = $DB->{dbh}->selectall_arrayref(
            $sql,
            { Slice => {} },
            $target_user_id, $draft_type_id, $search_pattern, $search_pattern
        );

        for my $row (@$rows) {
            my $draft_check = Everything::Node::draft->new({
                node_id            => $row->{node_id},
                author_user        => $target_user_id,
                publication_status => $row->{publication_status},
                collaborators      => $row->{collaborators}
            });

            if ( $draft_check->can_read_node($user) ) {
                push @drafts,
                    {
                    node_id    => $row->{node_id},
                    title      => $row->{title},
                    createtime => $row->{createtime},
                    status     => $row->{status_title} || 'unknown',
                    doctext    => $row->{doctext} || ''
                    };
                last if scalar(@drafts) >= $limit;
            }
        }
    }
    else {
        # Searching own drafts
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
            AND (node.title LIKE ? OR document.doctext LIKE ?)
            ORDER BY node.createtime DESC
            LIMIT ?
        |;

        my $rows = $DB->{dbh}->selectall_arrayref(
            $sql,
            { Slice => {} },
            $user_id, $draft_type_id, $search_pattern, $search_pattern, $limit
        );

        # Transform rows to match expected format
        @drafts = map {
            {
                node_id    => $_->{node_id},
                title      => $_->{title},
                createtime => $_->{createtime},
                status     => $_->{status_title} || 'unknown',
                collaborators => $_->{collaborators} // '',
                doctext    => $_->{doctext} || ''
            }
        } @$rows;
    }

    return [
        $self->HTTP_OK,
        {
            success => 1,
            drafts  => \@drafts,
            query   => $query
        }
    ];
}

sub get_draft {
    my ( $self, $REQUEST, $draft_id ) = @_;

    $draft_id = int( $draft_id || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'invalid_id' } ]
      unless $draft_id > 0;

    my $user_id = $REQUEST->user->node_id;
    my $DB      = $self->DB;

    my $draft = $DB->getNodeById($draft_id);
    return [ $self->HTTP_NOT_FOUND, { success => 0, error => 'not_found' } ]
      unless $draft && $draft->{type}{title} eq 'draft';

    unless ( $self->APP->get_blessed_node($draft)->can_read_node( $REQUEST->user ) ) {
        return [
            $self->HTTP_FORBIDDEN,
            { success => 0, error => 'permission_denied' }
        ];
    }

    # Get document text
    my $doctext =
      $DB->{dbh}
      ->selectrow_array( 'SELECT doctext FROM document WHERE document_id = ?',
        {}, $draft_id )
      || '';

    # Get publication status title
    my $status_title = $DB->{dbh}->selectrow_array(
'SELECT title FROM node WHERE node_id = (SELECT publication_status FROM draft WHERE draft_id = ?)',
        {}, $draft_id
    ) || 'unknown';

    return [
        $self->HTTP_OK,
        {
            success => 1,
            draft   => {
                node_id    => $draft->{node_id},
                title      => $draft->{title},
                doctext    => $doctext,
                status     => $status_title,
                createtime => $draft->{createtime},
                ( $draft->{author_user} == $user_id
                    ? ( collaborators => $draft->{collaborators} // '' )
                    : () )
            }
        }
    ];
}

sub create_draft {
    my ( $self, $REQUEST ) = @_;

    # Get raw POSTDATA - do NOT decode_utf8 before decode_json
    # decode_json expects UTF-8 bytes and handles the decoding internally
    my $postdata = $REQUEST->POSTDATA;

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };
    return [ $self->HTTP_BAD_REQUEST,
        { success => 0, error => 'invalid_json' } ]
      unless $json_ok && $data;

    my $title   = $data->{title} || 'Untitled Draft';
    my $doctext = $data->{doctext} // '';

    my $user_id = $REQUEST->user->node_id;
    my $DB      = $self->DB;
    my $APP     = $self->APP;

    # Clean the title
    $title = $APP->cleanNodeName($title) || 'untitled draft';

    # Get draft type and default status
    my $draft_type     = $DB->getType('draft');
    my $private_status = $DB->getNode( 'private', 'publication_status' );

    # Check for duplicate titles
    my $base_title = $title;
    my $count      = 1;
    while (
        $DB->{dbh}->selectrow_array(
'SELECT node_id FROM node WHERE title = ? AND type_nodetype = ? AND author_user = ?',
            {},
            $title,
            $draft_type->{node_id},
            $user_id
        )
      )
    {
        $title = "$base_title ($count)";
        $count++;
    }

# Create the draft node
# insertNode signature: ($title, $TYPE, $USER, $NODEDATA, $skip_maintenance)
# NODEDATA is passed to updateNode after creation, so we can set doctext and publication_status there
    my $nodedata = {
        doctext            => $doctext,
        publication_status => $private_status->{node_id}
    };

    my $draft_id =
      $DB->insertNode( $title, $draft_type, $REQUEST->user->NODEDATA,
        $nodedata );
    return [
        $self->HTTP_INTERNAL_SERVER_ERROR,
        { success => 0, error => 'insert_failed' }
      ]
      unless $draft_id;

    if ( my $parent_id = $self->as_id( $data->{parent_e2node} ) ) {
        my $parent = $DB->getNodeById($parent_id);
        $APP->node_by_id($draft_id)->attach_to($parent_id)
          if $parent && $parent->{type}{title} eq 'e2node';
    }

    return [
        $self->HTTP_OK,
        {
            success => 1,
            draft   => {
                node_id => $draft_id,
                title   => $title,
                status  => 'private'
            }
        }
    ];
}

sub update_draft {
    my ( $self, $REQUEST, $draft_id ) = @_;

    $draft_id = int( $draft_id || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'invalid_id' } ]
      unless $draft_id > 0;

    # Get raw POSTDATA - do NOT decode_utf8 before decode_json
    # decode_json expects UTF-8 bytes and handles decoding internally
    my $postdata = $REQUEST->POSTDATA;

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };
    return [ $self->HTTP_BAD_REQUEST,
        { success => 0, error => 'invalid_json' } ]
      unless $json_ok && $data;

    my $user_id = $REQUEST->user->node_id;
    my $DB      = $self->DB;
    my $APP     = $self->APP;

    # Get the draft, fresh from the database: the save below writes every field that differs
    # from the stored row, so a copy older than this request could put back a change made
    # meanwhile on another worker (an editor marking it reviewed, say).
    my $draft = $DB->getNodeById( $draft_id, 'force' );
    return [ $self->HTTP_NOT_FOUND, { success => 0, error => 'not_found' } ]
      unless $draft;

    # If the draft was already published (converted to writeup), return success gracefully
    # This handles autosave requests that arrive after publish completed
    if ( $draft->{type}{title} eq 'writeup' ) {
        return [
            $self->HTTP_OK,
            {
                success           => 1,
                already_published => 1,
                writeup_id        => $draft_id,
                message           => 'Draft was already published as a writeup'
            }
        ];
    }

    # Verify it's actually a draft
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'not_a_draft' } ]
      unless $draft->{type}{title} eq 'draft';

    # The author, or a collaborator the draft lets edit it (#4760). Collaborators change the text
    # and title, as the original draft page let them; status (and publishing, deleting) stays
    # with the author.
    my $author_id = $draft->{author_user};
    my $is_author = $author_id == $user_id;
    unless ( $APP->get_blessed_node($draft)->can_edit( $REQUEST->user ) ) {
        return [
            $self->HTTP_FORBIDDEN,
            { success => 0, error => 'permission_denied' }
        ];
    }
    return [
        $self->HTTP_OK,
        {
            success => 0,
            error   => 'permission_denied',
            message => q{Only the author can change a draft's status}
        }
    ] if exists $data->{status} && !$is_author;

    # A status an author can choose, or the one it already has (the form sends it back)
    my ( $status_node, $old_status );
    if ( exists $data->{status} ) {
        $old_status = $DB->{dbh}->selectrow_array(
            'SELECT publication_status FROM draft WHERE draft_id = ?', {}, $draft_id ) || 0;

        # A few old drafts have no status, which the form is given, and sends back, as "unknown"
        delete $data->{status} if !$old_status && ( $data->{status} // '' ) eq 'unknown';
    }
    if ( exists $data->{status} ) {
        $status_node = $DB->getNode( $data->{status}, 'publication_status' );
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'invalid_status',
                message => 'That status is not available for a draft'
            }
        ] unless $status_node
            && ( $status_node->{node_id} == $old_status
                || grep { $_ eq $status_node->{title} } @USER_STATUSES );
    }
    return [
        $self->HTTP_OK,
        {
            success => 0,
            error   => 'permission_denied',
            message => q{Only the author can change who collaborates on a draft}
        }
    ] if exists $data->{collaborators} && !$is_author;

    # Check the collaborator list before saving anything, so a typo doesn't half-save (#4773)
    my $collaborators;
    if ( exists $data->{collaborators} ) {
        my $problem;
        ( $collaborators, $problem ) =
          $self->_collaborator_list( $data->{collaborators} );
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'invalid_collaborators',
                message => $problem
            }
        ] if $problem;
    }

    my $updated = {};
    my $notify_review;

    # Update doctext if provided
    if ( exists $data->{doctext} ) {

        # Stash current content to version history before overwriting
        my $current_doctext =
          $DB->{dbh}->selectrow_array(
            'SELECT doctext FROM document WHERE document_id = ?',
            {}, $draft_id );

        # Only stash if there's existing content and it's different. The history is the
        # author's, whoever saves, so the author can see and restore what a collaborator replaced.
        if ( defined $current_doctext && $current_doctext ne $data->{doctext} )
        {
            $DB->{dbh}->do(
'INSERT INTO autosave (author_user, node_id, doctext, createtime, save_type) VALUES (?, ?, ?, NOW(), ?)',
                {}, $author_id, $draft_id, $current_doctext, 'manual'
            );

            # Prune old versions - keep last 20
            $self->_prune_version_history( $author_id, $draft_id );
        }

        $draft->{doctext} = $data->{doctext};
        $updated->{doctext} = 1;
    }

    # Update title if provided
    if ( exists $data->{title} && $data->{title} ne $draft->{title} ) {
        my $new_title =
          $APP->cleanNodeName( $data->{title} ) || 'untitled draft';

        # Check for duplicates among the author's drafts
        my $base_title = $new_title;
        my $count      = 1;
        while (
            $DB->{dbh}->selectrow_array(
'SELECT node_id FROM node WHERE title = ? AND type_nodetype = ? AND author_user = ? AND node_id != ?',
                {},
                $new_title,
                $draft->{type_nodetype},
                $author_id,
                $draft_id
            )
          )
        {
            $new_title = "$base_title ($count)";
            $count++;
        }

        $draft->{title} = $new_title;
        $updated->{title} = $new_title;
    }

    # Update publication status if provided
    if ($status_node) {
        $draft->{publication_status} = $status_node->{node_id};
        $updated->{status} = $status_node->{title};
        $notify_review = $status_node->{title} eq 'review'
          && $old_status != $status_node->{node_id};
    }

    # Update collaborators if provided (the author only; checked above)
    if ( defined $collaborators
        && $collaborators ne ( $draft->{collaborators} // '' ) )
    {
        $draft->{collaborators} = $collaborators;
        $updated->{collaborators} = $collaborators;
    }

    # One save for everything above. updateNode bumps the draft's version, so every worker's
    # cached copy is reloaded; a raw write would leave the old text current on the others.
    # The draft_update maintenance hook is skipped: its title and review handling are done here.
    if (%$updated) {
        $DB->updateNode( $draft, -1, undef, 'skip maintenance' )
          or return [ $self->HTTP_OK, { success => 0, error => 'update_failed' } ];
    }

    # If changing to review, notify editors
    $self->_notify_review( $draft_id, $user_id ) if $notify_review;

    # Fetch current doctext from database to return as source of truth
    my $current_doctext = $DB->{dbh}->selectrow_array(
        'SELECT doctext FROM document WHERE document_id = ?',
        {}, $draft_id
    );

    return [
        $self->HTTP_OK,
        {
            success  => 1,
            updated  => $updated,
            draft_id => $draft_id,
            doctext  => $current_doctext
        }
    ];
}

# A draft's collaborators, as the author typed them: user and usergroup names (or "everybody")
# between commas (#4773). Returns the list to store -- each name as the site spells it, once,
# joined with ", " -- or (undef, a message for the author) when a name isn't a user or usergroup.
sub _collaborator_list {
    my ( $self, $raw ) = @_;

    return ( undef, 'Collaborators must be names between commas' )
      if ref $raw;
    $raw //= '';

    my $DB       = $self->DB;
    my $guest_id = $Everything::CONF->guest_user;
    my ( @names, @unknown, %seen );
    for my $name ( split /,/, $raw ) {
        $name =~ s/^\s+|\s+$//g;
        next if $name eq '' || $seen{ lc $name }++;

        if ( lc $name eq 'everybody' ) {
            push @names, 'everybody';
            next;
        }
        my $node = $DB->getNode( $name, 'user' )
          || $DB->getNode( $name, 'usergroup' );
        return ( undef, q{Guest User can't be a collaborator} )
          if $node && $guest_id && $node->{node_id} == $guest_id;
        if ( !$node ) {
            push @unknown, $name;
            next;
        }
        push @names, $node->{title} unless $seen{ "id:$node->{node_id}" }++;
    }

    return ( undef,
        'No user or usergroup called ' . join( ', ', map { qq{"$_"} } @unknown ) )
      if @unknown;

    my $list = join ', ', @names;
    return ( undef, 'That list is too long: collaborators fit in 255 characters' )
      if length $list > 255;

    return ( $list, undef );
}

# DELETE /api/drafts/:id - Delete a draft (author only)
sub delete_draft {
    my ( $self, $REQUEST, $id ) = @_;

    my $user = $REQUEST->user;
    my $DB   = $self->DB;

    # Must be logged in
    if ( $user->is_guest ) {
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'Must be logged in to delete drafts'
            }
        ];
    }

    # Get the draft
    my $draft = $DB->getNodeById($id);
    unless ($draft) {
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'Draft not found'
            }
        ];
    }

    # Verify it's a draft type
    unless ( $draft->{type}{title} eq 'draft' ) {
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'Node is not a draft'
            }
        ];
    }

    # Only the author can delete their own drafts (or admins/gods)
    my $is_author = $draft->{author_user} == $user->node_id;
    my $is_admin  = $user->is_admin;

    unless ( $is_author || $is_admin ) {
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'You can only delete your own drafts'
            }
        ];
    }

    # Delete associated autosave entries
    my $dbh = $DB->{dbh};
    $dbh->do( 'DELETE FROM autosave WHERE node_id = ?', {}, $id );

    # Delete associated nodenotes
    $dbh->do( 'DELETE FROM nodenote WHERE nodenote_nodeid = ?', {}, $id );

    # Delete links to/from this draft
    $dbh->do( 'DELETE FROM links WHERE from_node = ? OR to_node = ?', {}, $id, $id );

    # Delete the draft node itself. The author or an admin was checked above, and a draft's type
    # has no deleters, so the delete is authorized as the superuser (-1); the person deleting it
    # is recorded as the one who did.
    my $success = $DB->nukeNode($draft, -1, undef, undef, $user->NODEDATA);

    if ($success) {
        return [
            $self->HTTP_OK,
            {
                success => 1,
                message => 'Draft deleted successfully'
            }
        ];
    }
    else {
        return [
            $self->HTTP_OK,
            {
                success => 0,
                error   => 'Failed to delete draft'
            }
        ];
    }
}

sub _notify_review {
    my ( $self, $draft_id, $author_id ) = @_;

    # Add a nodenote that author requested review
    my $note_sql = q|
        INSERT INTO nodenote (nodenote_nodeid, noter_user, notetext, timestamp)
        VALUES (?, 0, 'author requested review', NOW())
    |;
    $self->DB->{dbh}->do( $note_sql, {}, $draft_id );

    return;
}

sub _prune_version_history {
    my ( $self, $user_id, $node_id, $max ) = @_;

    $max //= 20;
    my $dbh = $self->DB->{dbh};

    # Find IDs to keep (the N most recent)
    my $keep_sql = q|
        SELECT autosave_id
        FROM autosave
        WHERE author_user = ? AND node_id = ?
        ORDER BY createtime DESC
        LIMIT ?
    |;

    my $keep_ids =
      $dbh->selectcol_arrayref( $keep_sql, {}, $user_id, $node_id, $max );

    if ( $keep_ids && @$keep_ids ) {
        my $placeholders = join( ',', ('?') x scalar(@$keep_ids) );
        my $delete_sql   = qq|
            DELETE FROM autosave
            WHERE author_user = ? AND node_id = ? AND autosave_id NOT IN ($placeholders)
        |;
        $dbh->do( $delete_sql, {}, $user_id, $node_id, @$keep_ids );
    }

    return;
}

=head2 POST /api/drafts/:id/parent

Set or change the parent e2node for a draft. If the e2node doesn't exist,
it will be created automatically.

Request body:
{
  "e2node_title": "Name of the e2node"
}

or:
{
  "e2node_id": 12345
}

Returns the e2node information on success.

=cut

sub set_parent_e2node {
    my ( $self, $REQUEST, $draft_id ) = @_;

    $draft_id = int( $draft_id || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'invalid_id' } ]
      unless $draft_id > 0;

    # Get raw POSTDATA - do NOT decode_utf8 before decode_json
    # decode_json expects UTF-8 bytes and handles decoding internally
    my $postdata = $REQUEST->POSTDATA;

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };
    return [ $self->HTTP_BAD_REQUEST,
        { success => 0, error => 'invalid_json' } ]
      unless $json_ok && $data;

    my $user_id = $REQUEST->user->node_id;
    my $DB      = $self->DB;
    my $APP     = $self->APP;

    # Get the draft
    my $draft = $DB->getNodeById($draft_id);
    return [ $self->HTTP_NOT_FOUND, { success => 0, error => 'not_found' } ]
      unless $draft && $draft->{type}{title} eq 'draft';

    # Check ownership
    unless ( $draft->{author_user} == $user_id ) {
        return [
            $self->HTTP_FORBIDDEN,
            { success => 0, error => 'permission_denied' }
        ];
    }

    # A new e2node is made by whoever the writeup will be published as, so its page doesn't
    # name the real publisher
    my $creator = $REQUEST->user->NODEDATA;
    if ( defined $data->{publish_as} && length $data->{publish_as} ) {
        my $target_id = $REQUEST->user->can_publish_as( $data->{publish_as} );
        return [
            $self->HTTP_OK,
            { success => 0, error => 'cannot_publish_as',
              message => "You are not allowed to publish as '$data->{publish_as}'." }
        ] unless $target_id;
        $creator = $DB->getNodeById($target_id);
    }

    my $e2node;
    my $e2node_created = 0;

    # Get or create e2node by ID or title
    if ( my $e2node_id = int( $data->{e2node_id} || 0 ) ) {
        # Lookup by ID
        $e2node = $DB->getNodeById($e2node_id);
        unless ( $e2node && $e2node->{type}{title} eq 'e2node' ) {
            return [
                $self->HTTP_BAD_REQUEST,
                {
                    success => 0,
                    error   => 'invalid_e2node',
                    message => 'E2node with that ID not found'
                }
            ];
        }
    }
    elsif ( my $e2node_title = $data->{e2node_title} ) {
        # Clean the title
        $e2node_title = $APP->cleanNodeName($e2node_title);
        unless ($e2node_title) {
            return [
                $self->HTTP_BAD_REQUEST,
                {
                    success => 0,
                    error   => 'invalid_title',
                    message => 'E2node title is invalid'
                }
            ];
        }

        # Try to find existing e2node
        $e2node = $DB->getNode( $e2node_title, 'e2node' );

        # Create if it doesn't exist
        unless ($e2node) {
            my $e2node_type = $DB->getType('e2node');
            my $e2node_id = $DB->insertNode( $e2node_title, $e2node_type, $creator );

            unless ($e2node_id) {
                return [
                    $self->HTTP_INTERNAL_SERVER_ERROR,
                    {
                        success => 0,
                        error   => 'create_failed',
                        message => 'Failed to create e2node'
                    }
                ];
            }

            $e2node         = $DB->getNodeById($e2node_id);
            $e2node_created = 1;
        }
    }
    else {
        return [
            $self->HTTP_BAD_REQUEST,
            {
                success => 0,
                error   => 'missing_e2node',
                message => 'Either e2node_id or e2node_title is required'
            }
        ];
    }

    $APP->get_blessed_node($draft)->attach_to( $e2node->{node_id} );

    # Clear cache
    $DB->getCache->removeNode($draft);

    return [
        $self->HTTP_OK,
        {
            success => 1,
            e2node  => {
                node_id => $e2node->{node_id},
                title   => $e2node->{title},
                created => $e2node_created ? JSON::true : JSON::false
            },
            message => $e2node_created
            ? "Created new e2node '$e2node->{title}'"
            : "Set parent e2node to '$e2node->{title}'"
        }
    ];
}

=head2 publishas_options($REQUEST)

GET /api/drafts/publishas_options -- the system accounts the current user may
publish a writeup AS (canpublishas, #4354). Drives the publish-as picker in the
draft editing/publish controls. Returns { success, options => [{title, node_id}] }.

=cut

sub publishas_options {
    my ( $self, $REQUEST ) = @_;
    return [
        $self->HTTP_OK,
        { success => 1, options => $REQUEST->user->publish_as_accounts }
    ];
}

sub publish_draft {
    my ( $self, $REQUEST, $draft_id ) = @_;

    $draft_id = int( $draft_id || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'invalid_id' } ]
      unless $draft_id > 0;

    # Get raw POSTDATA - do NOT decode_utf8 before decode_json
    # decode_json expects UTF-8 bytes and handles decoding internally
    my $postdata = $REQUEST->POSTDATA;

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };
    return [ $self->HTTP_BAD_REQUEST,
        { success => 0, error => 'invalid_json' } ]
      unless $json_ok && $data;

    my $user  = $REQUEST->user;
    my $APP   = $self->APP;
    my $draft = $APP->node_by_id($draft_id);
    return [ $self->HTTP_NOT_FOUND, { success => 0, error => 'not_found' } ]
      unless $draft;

    # Asked again because the reply to the first time got lost
    if ( $draft->type->title eq 'writeup' ) {
        return [
            $self->HTTP_OK,
            {
                success           => 1,
                already_published => 1,
                writeup_id        => $draft_id,
                e2node_id         => $draft->NODEDATA->{parent_e2node},
                message           => 'Draft was already published'
            }
        ];
    }

    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'not_a_draft' } ]
      unless $draft->type->title eq 'draft';

    return [ $self->HTTP_FORBIDDEN, { success => 0, error => 'permission_denied' } ]
      unless $draft->is_by($user);

    return $self->_refused( 'publish_not_allowed', 'You are currently not allowed to publish writeups.' )
      unless $user->can_publish;

    # They may publish their own draft as another account, which becomes its author
    my $author_id;
    if ( defined $data->{publish_as} && length $data->{publish_as} ) {
        $author_id = $user->can_publish_as( $data->{publish_as} );
        return [
            $self->HTTP_FORBIDDEN,
            {
                success => 0,
                error   => 'cannot_publish_as',
                message => "You are not allowed to publish as '$data->{publish_as}'."
            }
        ] unless $author_id;
    }

    my $e2node_id = int( $data->{parent_e2node} || 0 );
    return $self->_bad_request( 'missing_parent', 'parent_e2node is required' )
      unless $e2node_id > 0;

    my $e2node = $APP->node_by_id($e2node_id);
    return $self->_bad_request( 'invalid_parent', 'Invalid e2node ID' )
      unless $e2node && $e2node->type->title eq 'e2node';

    return $self->_refused( 'node_locked', 'This node is locked and cannot accept new writeups' )
      if $e2node->nodelock;

    return $self->_refused( 'empty_draft', 'This draft is empty. Write something before you publish it.' )
      unless $draft->has_text;

    my $writeuptype_id = int( $data->{wrtype_writeuptype} || 0 );
    return $self->_bad_request( 'missing_writeuptype', 'wrtype_writeuptype is required' )
      unless $writeuptype_id > 0;

    my $writeuptype = $APP->node_by_id($writeuptype_id);
    return $self->_bad_request( 'invalid_writeuptype', 'Invalid writeuptype ID' )
      unless $writeuptype && $writeuptype->type->title eq 'writeuptype';

    return $self->_refused( 'writeuptype_not_allowed',
        "The '" . $writeuptype->title . "' writeup type can only be set by editors." )
      unless $writeuptype->can_be_chosen_by($user);

    my $published = $draft->publish( $user, $e2node, $writeuptype, {
        author_id          => $author_id,
        feedback_policy_id => $self->as_id( $data->{feedback_policy_id} ),
        notnew             => $data->{notnew},
    } );

    if ( ( $published->{error} // '' ) eq 'already_have_writeup' ) {
        my $title = $e2node->title;
        my $refused = $self->_refused( 'already_have_writeup',
            $author_id && $author_id != $user->node_id
            ? "$data->{publish_as} already has a writeup in \"$title\"."
            : "You already have a writeup in \"$title\". Edit that one instead." );
        $refused->[1]{writeup_id} = $published->{writeup_id};
        return $refused;
    }

    return $self->_publish_reply( $published, $draft_id, $e2node_id, 'Draft published successfully' );
}

sub _refused {
    my ( $self, $error, $message ) = @_;
    return [ $self->HTTP_OK, { success => 0, error => $error, message => $message } ];
}

sub _bad_request {
    my ( $self, $error, $message ) = @_;
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => $error, message => $message } ];
}

# What publishing or republishing it came to
sub _publish_reply {
    my ( $self, $published, $draft_id, $e2node_id, $message ) = @_;

    return [
        $self->HTTP_OK,
        {
            success    => 1,
            writeup_id => $draft_id,
            e2node_id  => $e2node_id,
            message    => $message
        }
    ] unless $published->{error};

    return [
        $self->HTTP_CONFLICT,
        {
            success => 0,
            error   => 'node_locked',
            message => 'E2node is locked by another operation. Please try again.'
        }
    ] if $published->{error} eq 'node_locked';

    return $self->_refused( $published->{error}, "That didn't work, and nothing has changed. Please try again." );
}

sub render_preview {
    my ( $self, $REQUEST ) = @_;

    # Get raw POSTDATA - do NOT decode_utf8 before decode_json
    my $postdata = $REQUEST->POSTDATA;

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };
    return [ $self->HTTP_BAD_REQUEST,
        { success => 0, error => 'invalid_json' } ]
      unless $json_ok && $data;

    my $html = $data->{html} // '';

    # Use E2's parseLinks to convert [link] syntax to actual links
    my $APP      = $self->APP;
    my $rendered = $APP->parseLinks($html);

    return [
        $self->HTTP_OK,
        {
            success => 1,
            html    => $rendered
        }
    ];
}

=head2 POST /api/drafts/:id/republish

Republish a removed draft as a writeup.

For editors/admins to restore writeups that were removed.
- Draft must have publication_status='removed'
- Only editors or admins can republish
- Creates e2node if it doesn't exist
- Uses createtime as publishtime (original publish date)
- Sets notnew=1 (hidden from New Writeups)
- Keeps the votes and C!s it had

Request body:
{
  "e2node_title": "title of the e2node",
  "e2node_id": 123 (optional, use existing e2node),
  "wrtype_writeuptype": 456
}

=cut

sub republish_draft {
    my ( $self, $REQUEST, $draft_id ) = @_;

    $draft_id = int( $draft_id || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'invalid_id' } ]
      unless $draft_id > 0;

    # Get raw POSTDATA - do NOT decode_utf8 before decode_json
    my $postdata = $REQUEST->POSTDATA;

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };
    return [ $self->HTTP_BAD_REQUEST,
        { success => 0, error => 'invalid_json' } ]
      unless $json_ok && $data;

    my $user = $REQUEST->user;
    my $DB   = $self->DB;
    my $APP  = $self->APP;

    # Only editors or admins can republish
    return [
        $self->HTTP_FORBIDDEN,
        { success => 0, error => 'Only editors or admins can republish removed drafts' }
    ] unless $user->is_editor;

    my $draft = $APP->node_by_id($draft_id);
    return [ $self->HTTP_NOT_FOUND, { success => 0, error => 'not_found' } ]
      unless $draft && $draft->type->title eq 'draft';

    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'Only removed drafts can be republished' } ]
      unless ( $draft->publication_status // '' ) eq 'removed';

    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'e2node_title is required' } ]
      unless $data->{e2node_title};
    my $e2node_title = $APP->cleanNodeName( $data->{e2node_title} );

    my $writeuptype_id = int( $data->{wrtype_writeuptype} || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'wrtype_writeuptype is required' } ]
      unless $writeuptype_id > 0;

    my $writeuptype = $APP->node_by_id($writeuptype_id);
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'Invalid writeuptype ID' } ]
      unless $writeuptype && $writeuptype->type->title eq 'writeuptype';

    # The e2node they chose, or the one with that title, made if there isn't one
    my $e2node;
    if ( my $e2node_id = int( $data->{e2node_id} || 0 ) ) {
        $e2node = $APP->node_by_id($e2node_id);
        return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'Invalid e2node ID' } ]
          unless $e2node && $e2node->type->title eq 'e2node';
    }
    else {
        $e2node = $APP->node_by_name( $e2node_title, 'e2node' );
        unless ($e2node) {
            my $new_id = $DB->insertNode( $e2node_title, $DB->getType('e2node'), $user->NODEDATA );
            return [ $self->HTTP_INTERNAL_SERVER_ERROR, { success => 0, error => 'Failed to create e2node' } ]
              unless $new_id;
            $e2node = $APP->node_by_id($new_id);
        }
    }

    return $self->_refused( 'node_locked', 'This node is locked and cannot accept new writeups' )
      if $e2node->nodelock;

    return $self->_publish_reply( $draft->republish( $user, $e2node, $writeuptype ),
        $draft_id, $e2node->node_id, 'Draft republished successfully' );
}

=head2 POST /api/drafts/:id/mark_reviewed

Editor-only. Marks a draft currently in 'review' publication_status as
review-completed:

  * sets the draft's publication_status back to 'private' (the safest default
    — author can re-promote if they want findability while iterating).
  * inserts a noter_user=0 audit nodenote with text
    "Marked reviewed by <editor>". The DataStash::reviewdrafts query keys on
    "no newer noter_user=0 note than the original request" — inserting this
    note alone would be enough to drop the draft from the For Review nodelet,
    but we also clear the publication_status so the author isn't stuck
    waiting on a review that's already happened.

Returns the new draft state.

=cut

sub mark_reviewed {
    my ( $self, $REQUEST, $draft_id ) = @_;

    $draft_id = int( $draft_id || 0 );
    return [ $self->HTTP_BAD_REQUEST, { success => 0, error => 'invalid_id' } ]
      unless $draft_id > 0;

    my $user = $REQUEST->user;
    my $DB   = $self->DB;

    unless ( $user->is_editor ) {
        return [
            $self->HTTP_FORBIDDEN,
            { success => 0, error => 'permission_denied',
              message => 'Only editors can mark drafts reviewed' }
        ];
    }

    # Fresh from the database, as in update_draft: the save below writes every
    # field that differs from the stored row.
    my $draft = $DB->getNodeById( $draft_id, 'force' );
    return [ $self->HTTP_NOT_FOUND, { success => 0, error => 'not_found' } ]
      unless $draft && $draft->{type}{title} eq 'draft';

    my $review_status = $DB->getNode( 'review', 'publication_status' );
    unless ($review_status) {
        return [
            $self->HTTP_INTERNAL_SERVER_ERROR,
            { success => 0, error => 'config_error',
              message => 'review publication_status not found' }
        ];
    }

    # Read publication_status directly from the draft table: the check is
    # against the stored state, whatever this worker has cached.
    my $current_status = $DB->{dbh}->selectrow_array(
        'SELECT publication_status FROM draft WHERE draft_id = ?',
        {}, $draft_id );

    unless ( defined $current_status
        && $current_status == $review_status->{node_id} )
    {
        return [
            $self->HTTP_BAD_REQUEST,
            { success => 0, error => 'not_in_review',
              message => 'Only drafts in review status can be marked reviewed' }
        ];
    }

    my $private_status = $DB->getNode( 'private', 'publication_status' );
    unless ($private_status) {
        return [
            $self->HTTP_INTERNAL_SERVER_ERROR,
            { success => 0, error => 'config_error',
              message => 'private publication_status not found' }
        ];
    }

    # Audit note. noter_user=0 matches the marker used by _notify_review when
    # the draft was first put up for review; the DataStash::reviewdrafts
    # subquery treats any newer noter_user=0 note as "the review request was
    # answered" and drops the draft from the For Review list.
    my $editor_title = $user->title || 'an editor';
    $DB->{dbh}->do(
        q|INSERT INTO nodenote (nodenote_nodeid, noter_user, notetext, timestamp)
          VALUES (?, 0, ?, NOW())|,
        {},
        $draft_id, "Marked reviewed by $editor_title"
    );

    # Status reset, saved like update_draft's (which this doesn't call: that
    # endpoint requires author ownership). updateNode bumps the version, so
    # every worker reloads the draft.
    $draft->{publication_status} = $private_status->{node_id};
    $DB->updateNode( $draft, -1, undef, 'skip maintenance' )
      or return [ $self->HTTP_OK, { success => 0, error => 'update_failed' } ];

    return [
        $self->HTTP_OK,
        {
            success  => 1,
            draft_id => $draft_id,
            status   => 'private',
            message  => 'Draft marked reviewed'
        }
    ];
}

guard NoGuest => qw(
    list_or_create get_or_update search_drafts set_parent_e2node publish_draft republish_draft mark_reviewed
    render_preview
);


1;
