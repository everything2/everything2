use Object::Pad;

class Everything::API::e2nodes :isa(Everything::API::nodes);

use namespace::autoclean;

sub CREATE_ALLOWED { return 1 }

sub routes {
    my ($self) = @_;
    return {
        %{ $self->SUPER::routes },
        'POST /bulk-rename' => 'bulk_rename',
    };
}

# The title is cleaned the way every other form's is
sub translate_create_params
{
    my ($self, $postdata) = @_;
    return unless ref $postdata eq 'HASH' && defined $postdata->{title} && !ref $postdata->{title};
    my $title = Everything::Node->clean_title($postdata->{title}, 1);
    return unless length $title && length $title <= 240;
    return { %$postdata, title => $title };
}

=head2 bulk_rename

POST /api/e2nodes/bulk-rename

Bulk rename e2nodes. Editor-only operation.

Request body:
    {
        "renames": [
            { "from": "old title", "to": "new title" },
            ...
        ]
    }

=cut

sub bulk_rename {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;
    my $user = $REQUEST->user;

    # Editor-only operation
    unless ($user->is_editor) {
        return [$self->HTTP_OK, { success => 0, error => 'Permission denied' }];
    }

    # Parse request body
    my $data = $REQUEST->JSON_POSTDATA;

    unless ($data && ref($data) eq 'HASH' && ref($data->{renames}) eq 'ARRAY') {
        return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
    }

    my @renames = @{$data->{renames}};
    my @results = ();

    foreach my $rename (@renames) {
        next unless ref $rename eq 'HASH' && !ref $rename->{from} && !ref $rename->{to};
        my $from = $rename->{from} // '';
        my $typed = $rename->{to} // '';
        $typed =~ s/^\s+|\s+$//g;
        my $to = Everything::Node->clean_title($typed, 1);

        # Trim whitespace
        $from =~ s/^\s+|\s+$//g;

        next unless length($from) && length($to);
        if (length $to > 240) {
            push @results, { from => $from, to => $to, typed => $typed, status => 'error', message => 'That title is too long' };
            next;
        }

        my $result = {
            from   => $from,
            typed  => $typed,    # "to" as it was sent, before tidying
            to     => $to,
            status => 'unknown',
        };

        # Look up source e2node by title, then get full node by ID
        # Using getNodeById ensures proper table joins for updateNode
        my $lookup = $DB->getNode($from, 'e2node');

        if (!$lookup) {
            $result->{status} = 'not_found';
            $result->{message} = "No such e2node: $from";
            push @results, $result;
            next;
        }

        my $from_node = $DB->getNodeById($lookup->{node_id});
        my $real_from = $from_node->{title};
        my $change_caps_only = ($real_from ne $to && lc($real_from) eq lc($to));

        # Check if same title
        if ($real_from eq $to) {
            $result->{status} = 'no_change';
            $result->{message} = 'Titles are identical';
            push @results, $result;
            next;
        }

        # Check if target already exists (unless just changing capitalization)
        if (!$change_caps_only) {
            my $to_node = $DB->getNode($to, 'e2node');
            if ($to_node) {
                $result->{status} = 'target_exists';
                $result->{message} = "Target e2node already exists: $to";
                $result->{targetNodeId} = $to_node->{node_id};
                push @results, $result;
                next;
            }
        }

        # Perform the rename
        $result->{nodeId} = $from_node->{node_id};
        $from_node->{title} = $to;
        $DB->updateNode($from_node, -1);

        # Its writeups are titled after it. They stay in the order they're in.
        $self->APP->get_blessed_node($from_node)->repair('keep the order');

        $result->{status} = 'renamed';
        $result->{message} = 'Renamed and repaired';

        push @results, $result;
    }

    # Count results by status
    my %counts = ();
    foreach my $r (@results) {
        $counts{$r->{status}}++;
    }

    return [$self->HTTP_OK, {
        success => 1,
        results => \@results,
        counts  => \%counts,
    }];
}

1;
