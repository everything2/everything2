package Everything::API::nodeshells;

use Moose;
extends 'Everything::API';
with 'Everything::Form::username';

=head1 Everything::API::nodeshells

A member's nodeshells (e2nodes with no writeups), some at random, and bulk deletion of nodeshells for editors.

=cut

sub route {
    my ($self, $REQUEST, $extra) = @_;

    my %routes = (
        '' => 'list',
        'filled' => 'filled',
        'random' => 'random',
        'recent' => 'recent',
        'delete' => 'delete_nodeshells',
    );

    if (exists $routes{$extra}) {
        my $handler = $routes{$extra};
        return $self->$handler($REQUEST);
    }

    return [$self->HTTP_NOT_FOUND, { error => 'Unknown route' }];
}

=head2 list

GET /api/nodeshells?username=<name>

The nodeshells a member created, by title: your own unless C<username> names someone. With no such
user, C<state> is C<no_such_user> and the list is your own. Members only.

=cut

sub list {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    my $asked = $self->validate_username($REQUEST);
    my $for_user = $asked->{result} || $REQUEST->user;

    return [$self->HTTP_OK, {
        success => 1,
        for_user => { node_id => int($for_user->node_id), title => $for_user->title },
        state => $asked->{error},
        nodeshells => $self->APP->get_user_nodeshells($for_user),
    }];
}

=head2 delete_nodeshells

POST /api/nodeshells/delete

Accepts a list of nodeshell titles and attempts to delete each one.

Request body:
    {
        "nodeshells": ["title1", "title2", ...]
    }

Returns results for each nodeshell processed.

=cut

=head2 recent

GET /api/nodeshells/recent

The newest 50 nodeshells made in the last week, up to yesterday. Public.

=cut

sub recent {
    my ($self, $REQUEST) = @_;

    my $rows = $self->DB->{dbh}->selectall_arrayref(q{
        SELECT node.node_id, node.title, node.createtime
        FROM node JOIN e2node ON node_id = e2node_id
        LEFT JOIN nodegroup ON nodegroup_id = node.node_id
        WHERE node.createtime > DATE_SUB(CURDATE(), INTERVAL 1 WEEK)
          AND node.createtime < DATE_SUB(CURDATE(), INTERVAL 30 MINUTE)
          AND node.type_nodetype = ? AND nodegroup_id IS NULL
        ORDER BY node_id DESC LIMIT 50}, { Slice => {} }, $self->DB->getType('e2node')->{node_id});

    return [$self->HTTP_OK, {
        success => 1,
        nodeshells => [ map { { node_id => int($_->{node_id}), title => $_->{title}, createtime => $_->{createtime} } } @$rows ],
    }];
}

=head2 filled

GET /api/nodeshells/filled

The e2nodes you created that others have written in and you haven't, by title. Members only.

=cut

sub filled {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    my $me = $REQUEST->user->node_id;
    my $filled = $self->DB->{dbh}->selectall_arrayref(q{
        SELECT node_id, title FROM e2node JOIN node ON node_id = e2node_id
        WHERE createdby_user = ?
            AND EXISTS (SELECT 1 FROM nodegroup WHERE nodegroup_id = e2node_id)
            AND NOT EXISTS (SELECT 1 FROM writeup JOIN node AS mine ON mine.node_id = writeup_id
                WHERE parent_e2node = e2node_id AND mine.author_user = ?)
    }, { Slice => {} }, $me, $me);

    return [$self->HTTP_OK, {
        success => 1,
        nodeshells => [ sort { lc($a->{title}) cmp lc($b->{title}) } map { { node_id => int($_->{node_id}), title => $_->{title} } } @$filled ],
    }];
}

=head2 random

GET /api/nodeshells/random

Picks 1200 (C<num_searched>) node ids at random and answers with those that are e2nodes with no
writeups and no firmlinks. Members only.

=cut

sub random {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $REQUEST->user->is_guest;

    my $searched = 1200;
    my $max_id   = $DB->sqlSelect('MAX(node_id)', 'node');
    my $ids      = join ',', map { int(rand($max_id)) } 1 .. $searched;
    my $e2node   = $DB->getType('e2node')->{node_id};
    my $firmlink = $DB->getNode('firmlink', 'linktype');
    my $unlinked = $firmlink ? "AND NOT EXISTS (SELECT 1 FROM links WHERE linktype = $firmlink->{node_id} AND from_node = node.node_id)" : '';
    my $found    = $DB->{dbh}->selectall_arrayref(qq{
        SELECT node_id, title FROM node
        WHERE type_nodetype = $e2node AND node_id IN ($ids)
            AND NOT EXISTS (SELECT 1 FROM nodegroup WHERE nodegroup_id = node.node_id) $unlinked
    }, { Slice => {} });

    return [$self->HTTP_OK, {
        success => 1,
        num_searched => $searched,
        nodeshells => [ map { { node_id => int($_->{node_id}), title => $_->{title} } } @$found ],
    }];
}

sub delete_nodeshells {
    my ($self, $REQUEST) = @_;

    my $APP = $self->APP;
    my $DB = $self->DB;
    my $user = $REQUEST->user;
    my $USER = $user->NODEDATA;

    # Editor-only operation
    unless ($user->is_editor) {
        return [$self->HTTP_OK, { success => 0, error => 'Permission denied' }];
    }

    # Parse request body
    my $data = $REQUEST->JSON_POSTDATA;

    unless ($data && ref($data) eq 'HASH' && $data->{nodeshells}) {
        return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
    }

    my @nodeshell_titles = @{$data->{nodeshells}};
    my @results = ();

    # Get firmlink linktype ID
    my $firmlink_type = $DB->getNode('firmlink', 'linktype');
    my $firmlink_id = $firmlink_type ? $firmlink_type->{node_id} : 0;

    foreach my $title (@nodeshell_titles) {
        # Clean up title
        $title =~ s/^\s+|\s+$//g;  # trim
        $title =~ s/\[|\]//g;       # remove brackets if copy-pasted from links
        next unless length($title);

        my $result = {
            title => $title,
            status => 'unknown',
            message => '',
        };

        # Look up the nodeshell
        my $nodeshell = $DB->getNode($title, 'e2node');

        if (!$nodeshell) {
            $result->{status} = 'not_found';
            $result->{message} = "Doesn't exist as an e2node";
            push @results, $result;
            next;
        }

        $result->{node_id} = $nodeshell->{node_id};

        # Check if it has writeups (not empty)
        my $has_writeups = 0;
        if (defined($nodeshell->{group}) && ref($nodeshell->{group}) eq 'ARRAY') {
            $has_writeups = scalar(@{$nodeshell->{group}}) > 0;
        }

        if ($has_writeups) {
            $result->{status} = 'not_empty';
            $result->{message} = 'Has writeups - cannot delete';
            push @results, $result;
            next;
        }

        # Check for firmlinks
        if ($firmlink_id) {
            my $has_firmlink = $DB->sqlSelect(
                'to_node', 'links',
                "linktype = $firmlink_id AND from_node = $nodeshell->{node_id}"
            );

            if ($has_firmlink) {
                $result->{status} = 'has_firmlink';
                $result->{message} = 'Part of a firmlink - cannot delete';
                push @results, $result;
                next;
            }
        }

        # All checks passed - delete the nodeshell
        my $deleted = $DB->nukeNode($nodeshell, $USER);

        if ($deleted) {
            $result->{status} = 'deleted';
            $result->{message} = 'Deleted successfully';
        } else {
            $result->{status} = 'error';
            $result->{message} = 'Failed to delete';
        }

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
        counts => \%counts,
    }];
}

__PACKAGE__->meta->make_immutable;

1;
