use Object::Pad;

class Everything::API::historical_iron_noder_stats :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::historical_iron_noder_stats - a past year's Iron Noder challenge

=head1 DESCRIPTION

  GET /api/historical_iron_noder_stats?year=<2008 to 2030>

Public. Each iron noder's November writeups for the year (2013 unless given) and the totals.
C<has_voted> and the vote figures are the viewer's own.

  GET /api/historical_iron_noder_stats/current

Public. The same for this year.

=cut

sub routes { return { 'GET /' => 'show', 'GET /current' => 'current' }; }

sub show {
    my ($self, $REQUEST) = @_;

    my $DB = $self->DB;

    # Default to 2013 (the original hardcoded year)
    my ($year) = ($REQUEST->param('year') || '') =~ /\A\s*([0-9]{1,6})/;
    $year = int($year || 2013);

    # Validate year is reasonable (Iron Noder started around 2008)
    if ($year < 2008 || $year > 2030) {
        $year = 2013;
    }

    # Get the ironnoders usergroup for the specific year
    # Try year-specific group first, fall back to generic
    my $group_title = "ironnoders$year";
    my $group = $DB->getNode($group_title, 'usergroup');

    # Fall back to generic ironnoders group if year-specific doesn't exist
    unless ($group) {
        $group_title = 'ironnoders';
        $group = $DB->getNode($group_title, 'usergroup');
    }

    unless ($group) {
        return [$self->HTTP_OK, {
            success => 0,
            year => 0 + $year,
            available_years => [$self->_get_available_years],
            error => 'Unable to find a list of iron noders for this year.'
        }];
    }

    return [$self->HTTP_OK, {
        success => 1,
        group_title => $group_title,
        available_years => [$self->_get_available_years],
        %{ $self->_progress($group, $year, $REQUEST->user) },
    }];
}

# GET /api/historical_iron_noder_stats/current
sub current {
    my ($self, $REQUEST) = @_;

    my $year  = (localtime)[5] + 1900;
    my $group = $self->DB->getNode('ironnoders', 'usergroup')
        or return [$self->HTTP_OK, { success => 0, year => $year, error => 'Unable to find a list of iron noders.' }];

    my $progress = $self->_progress($group, $year, $REQUEST->user);
    delete $progress->{stats}{min_writeups_positive};
    return [$self->HTTP_OK, { success => 1, %$progress }];
}

# How each member of the group did that November, and the totals.
sub _progress {
    my ($self, $group, $year, $user) = @_;

    my $DB = $self->DB;
    my $date_min = $year . '-11-01';
    my $date_max = $year . '-12-01';
    my $user_id = $user->node_id;
    my $WRITEUP_COUNT_FOR_IRON = 30;
    my $MAX_DAYLOG_COUNT = 5;

    # Get group members
    my $group_members = $group->{group} || [];

    # Get writeup type ID
    my $writeup_type = $DB->getType('writeup');
    my $writeup_type_id = $writeup_type->{node_id};

    # Build participant list with writeups
    my @participants = ();
    my $stats = {
        total_writeups => 0,
        total_noders => 0,
        noders_with_writeups => 0,
        iron_noders => 0,
        min_writeups => undef,
        min_writeups_positive => undef,
        max_writeups => 0,
        your_writeups => 0,
        voted_writeups => 0
    };

    my %maintenance = map { $_ => 1 } @{ $self->CONF->maintenance_nodes };

    foreach my $member_id (@$group_members) {
        my $member = $DB->getNodeById($member_id, 'light');
        next unless $member;

        # Get writeups for this member in the date range
        my $writeups = $self->_get_member_writeups(
            $DB, $member_id, $writeup_type_id, $date_min, $date_max, $user_id
        );

        # Filter out maintenance nodes and excess daylogs
        my $daylog_count = 0;
        my @valid_writeups = ();
        my $excess_daylogs = 0;

        foreach my $wu (@$writeups) {
            next if $maintenance{ $wu->{parent_id} };

            my $is_daylog = $self->_is_daylog_node($wu->{parenttitle});
            if ($is_daylog) {
                $daylog_count++;
                if ($daylog_count <= $MAX_DAYLOG_COUNT) {
                    push @valid_writeups, $wu;
                } else {
                    $excess_daylogs++;
                }
            } else {
                push @valid_writeups, $wu;
            }
        }

        my $writeup_count = 0 + @valid_writeups; # scalar() of an empty list goes out as "0", not 0
        my $voted_count = 0 + grep { $_->{has_voted} } @valid_writeups;

        push @participants, {
            user => {
                node_id => int($member->{node_id}),
                title => $member->{title}
            },
            writeup_count => $writeup_count,
            excess_daylogs => $excess_daylogs,
            is_iron => $writeup_count >= $WRITEUP_COUNT_FOR_IRON ? 1 : 0,
            writeups => \@valid_writeups
        };

        # Update stats
        $stats->{total_noders}++;
        $stats->{total_writeups} += $writeup_count;
        if ($writeup_count > 0) {
            $stats->{noders_with_writeups}++;
            if (!defined $stats->{min_writeups_positive} || $writeup_count < $stats->{min_writeups_positive}) {
                $stats->{min_writeups_positive} = $writeup_count;
            }
        }
        if ($writeup_count >= $WRITEUP_COUNT_FOR_IRON) {
            $stats->{iron_noders}++;
        }
        if (!defined $stats->{min_writeups} || $writeup_count < $stats->{min_writeups}) {
            $stats->{min_writeups} = $writeup_count;
        }
        if ($writeup_count > $stats->{max_writeups}) {
            $stats->{max_writeups} = $writeup_count;
        }
        if ($member_id == $user_id) {
            $stats->{your_writeups} = $writeup_count;
        }
        $stats->{voted_writeups} += $voted_count;
    }

    # Sort participants alphabetically by username
    @participants = sort { lc($a->{user}{title}) cmp lc($b->{user}{title}) } @participants;

    # Calculate average
    if ($stats->{total_noders} > 0) {
        $stats->{average_writeups} = sprintf('%.2f', $stats->{total_writeups} / $stats->{total_noders});
    }

    # Calculate vote percentage
    my $other_writeups = $stats->{total_writeups} - $stats->{your_writeups};
    if ($other_writeups > 0) {
        $stats->{vote_percentage} = int(100 * $stats->{voted_writeups} / $other_writeups);
    }

    return {
        year => 0 + $year,
        participants => \@participants,
        stats => $stats,
        is_participant => (grep { $_->{user}{node_id} == $user_id } @participants) ? 1 : 0,
        writeup_goal => $WRITEUP_COUNT_FOR_IRON,
        max_daylogs => $MAX_DAYLOG_COUNT,
    };
}

sub _get_member_writeups {
    my ($self, $DB, $member_id, $writeup_type_id, $date_min, $date_max, $viewer_id) = @_;

    my $query = qq|
        SELECT
            node.node_id, node.title,
            parent.title AS parenttitle, writeup.parent_e2node,
            writeup.publishtime,
            CASE WHEN vote.vote_id IS NOT NULL THEN 1 ELSE 0 END AS has_voted
        FROM node
        LEFT OUTER JOIN vote ON voter_user = ? AND vote_id = node.node_id
        JOIN writeup ON node.node_id = writeup.writeup_id
        LEFT OUTER JOIN node AS parent ON writeup.parent_e2node = parent.node_id
        WHERE
            node.type_nodetype = ?
            AND node.author_user = ?
            AND writeup.publishtime >= ?
            AND writeup.publishtime < ?
        ORDER BY writeup.publishtime ASC
    |;

    my $sth = $DB->{dbh}->prepare($query);
    $sth->execute($viewer_id, $writeup_type_id, $member_id, $date_min, $date_max);

    my @writeups = ();
    while (my $row = $sth->fetchrow_hashref()) {
        push @writeups, {
            node_id => int($row->{node_id}),
            title => $row->{title},
            parenttitle => $row->{parenttitle},
            parent_id => int($row->{parent_e2node} || 0),
            publishtime => $row->{publishtime},
            has_voted => $row->{has_voted} ? 1 : 0
        };
    }
    $sth->finish();

    return \@writeups;
}

sub _is_daylog_node {
    my ($self, $parent_title) = @_;
    return 0 unless $parent_title;

    # Month Day, Year format
    return 1 if $parent_title =~ m/^(?:January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{1,2},\s+\d{4}$/i;

    # Dream/Editor/Root Log format
    return 1 if $parent_title =~ m/^(dream|editor|root)\s+log:/i;

    # Letters to the editors
    return 1 if $parent_title =~ m/^letters\s+to\s+the\s+editors:/i;

    return 0;
}

sub _get_available_years {
    my ($self) = @_;

    # Return all years from 2013 to current year
    # Iron Noder challenge has run annually since 2008, but user requested 2013+
    my $current_year = (localtime)[5] + 1900;
    my @years = ();

    # Generate years from 2013 to current year
    for (my $year = $current_year; $year >= 2013; $year--) {
        push @years, $year;
    }

    return @years;
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
