use Object::Pad;

class Everything::Page::findings :isa(Everything::Page);

use namespace::autoclean;
use Readonly;
use Everything::Search;

=head1 NAME

Everything::Page::findings - Findings page

=head1 DESCRIPTION

Displays search results when multiple nodes match a search query. Shows a list
of findings with nodeshells marked specially.

=head1 METHODS

=head2 buildReactData($REQUEST)

Returns data about search findings.

=cut

Readonly my $EXCERPT_LENGTH => 400;
Readonly my $EXCERPT_COUNT => 10;

sub buildReactData {
    my ($self, $REQUEST) = @_;

    # URL params via the transport-agnostic accessor ($REQUEST->param delegates to the
    # Plack-backed query object) so the pagestate API path parses them identically.
    # (routing-epoch param sweep, tranche T1 -- docs/controller-rationalization-inventory.md.)
    my $title = $REQUEST->param('node') || '';
    my $lastnode_id = $REQUEST->param('lastnode_id') || 0;
    my $is_guest = $REQUEST->user->is_guest;

    # If no title, return random node suggestion
    unless ($title) {
        return {
            type => 'findings',
            no_search_term => 1,
            message => 'Psst! Over here!'
        };
    }

    my @found = grep { $self->_may_find($_, $REQUEST->user) }
        @{ Everything::Search->titles($title, sounds_like => $REQUEST->param('soundex') ? 1 : 0) };
    my $writeups = $self->_writeup_counts([ map { $_->{node_id} } grep { $_->{type}{title} eq 'e2node' } @found ]);

    my @findings;
    foreach my $ND (@found) {
        my $type = $ND->{type}{title};
        my $count = $type eq 'e2node' ? $writeups->{$ND->{node_id}} || 0 : undef;
        my $is_nodeshell = defined $count && !$count ? 1 : 0;
        next if $is_guest && $is_nodeshell;

        push @findings, {
            node_id => int($ND->{node_id}),
            title => $ND->{title},
            type => $type,
            is_nodeshell => $is_nodeshell,
            ($count ? (writeup_count => $count) : ()),
        };
    }

    # Guests also get excerpts, and ads. So an e2node with an unwanted word in its title is left out, unless the
    # search has one too or there'd be nothing else to list: being found matters more than the ads.
    my $has_excerpts = 0;
    if ($is_guest) {
        my $unwanted = $self->_unwanted_words;
        my @clean = $title =~ $unwanted ? () : grep { $_->{type} ne 'e2node' || $_->{title} !~ $unwanted } @findings;
        $has_excerpts = $self->_add_excerpts(@clean ? (\@clean, $unwanted) : \@findings);
        @findings = @clean if @clean;
    }

    return {
        type => 'findings',
        search_term => $title,
        # Set when the "search term" is actually a non-existent node_id (e.g. /node/5),
        # so the no-results message reads "node ID 5" instead of a bare "5". (#4382)
        search_was_node_id => $REQUEST->param('not_found_by_id') ? 1 : 0,
        findings => \@findings,
        lastnode_id => $lastnode_id,
        has_excerpts => $has_excerpts
    };
}

# Whether a search may list a node for this reader. A row has only what the node table does, so a node with a rule of
# its own is loaded to ask it.
sub _may_find {
    my ($self, $ND, $user) = @_;
    my $type = $ND->{type}{title} // '';
    return 0 if !$type || $type eq 'writeup' || $type eq 'debatecomment';
    return $self->DB->canReadNode($user->NODEDATA, $ND) if $type eq 'e2node';

    my $node = $self->APP->node_by_id($ND->{node_id});
    return 0 unless $node && $node->can_read_node($user);
    return $user->is_admin || $user->has_role($self->DB->getNodeById($node->NODEDATA->{restricted})) if $type eq 'debate';
    return 1;
}

# How many writeups each of these e2nodes has, by its id. One with none isn't in it.
sub _writeup_counts {
    my ($self, $e2node_ids) = @_;
    return {} unless @$e2node_ids;
    my $rows = $self->DB->getDatabaseHandle->selectall_arrayref(
        'SELECT nodegroup_id, COUNT(*) FROM nodegroup WHERE nodegroup_id IN (' . join(', ', @$e2node_ids) . ') GROUP BY nodegroup_id');
    return { map { $_->[0] => $_->[1] } @{ $rows || [] } };
}

# Gives the first few e2nodes an excerpt. One with an unwanted word goes without, and the next one gets it instead.
# Returns whether there are any.
sub _add_excerpts {
    my ($self, $findings, $unwanted) = @_;

    my @waiting = grep { $_->{writeup_count} } @$findings;
    my $given = 0;
    while ($given < $EXCERPT_COUNT && (my @next = splice(@waiting, 0, $EXCERPT_COUNT))) {
        my $text = $self->_best_writeups([ map { $_->{node_id} } @next ]);
        foreach my $finding (@next) {
            last if $given >= $EXCERPT_COUNT;
            my $excerpt = $self->_excerpt($text->{$finding->{node_id}});
            next if !$excerpt || ($unwanted && $excerpt =~ $unwanted);
            $finding->{excerpt} = $excerpt;
            $given++;
        }
    }
    return $given > 0;
}

# The text of each of these e2nodes' writeup with the highest reputation, by the e2node's id
sub _best_writeups {
    my ($self, $e2node_ids) = @_;
    my $rows = $self->DB->getDatabaseHandle->selectall_arrayref(
        'SELECT best.nodegroup_id, document.doctext FROM (
           SELECT ng.nodegroup_id, ng.node_id,
                  ROW_NUMBER() OVER (PARTITION BY ng.nodegroup_id ORDER BY n.reputation DESC, ng.orderby ASC) AS place
           FROM nodegroup ng JOIN node n ON n.node_id = ng.node_id
           WHERE ng.nodegroup_id IN (' . join(', ', @$e2node_ids) . ')
         ) best JOIN document ON document.document_id = best.node_id
         WHERE best.place = 1');
    return { map { $_->[0] => $_->[1] } @{ $rows || [] } };
}

sub _excerpt {
    my ($self, $text) = @_;
    return unless $text;

    # Replace closing paragraph tags with space to preserve paragraph separation
    $text =~ s/<\/p>/ /gi;

    # Strip remaining HTML tags
    $text =~ s/<[^>]+>//g;

    # Strip E2 link syntax
    # Handle pipelinks: [target|display text] -> display text
    $text =~ s/\[[^\|\]]+\|([^\]]+)\]/$1/g;
    # Handle regular links: [link text] -> link text
    $text =~ s/\[([^\]]+)\]/$1/g;

    # HTML entities are decoded on the React side via decodeHtmlEntities(). No-break spaces
    # are whitespace here, so a writeup that opens with &nbsp; doesn't give an indented excerpt.
    $text =~ s/&nbsp;/ /gi;

    # Collapse whitespace
    $text =~ s/\s+/ /g;
    $text =~ s/^\s+//;
    $text =~ s/\s+$//;

    # Truncate to excerpt length
    if (length($text) > $EXCERPT_LENGTH) {
        $text = substr($text, 0, $EXCERPT_LENGTH);
        # Try to break at word boundary
        $text =~ s/\s+\S*$//;
        $text .= '...';
    }

    return $text;
}

# Matches a word that ads shouldn't be shown next to, or one that starts with it
sub _unwanted_words {
    my ($self) = @_;
    my $any = join '|', map { quotemeta } @{ $self->CONF->google_ads_badwords };
    return $any ? qr/\b(?:$any)/i : qr/(?!)/;
}

1;

=head1 SEE ALSO

L<Everything::Page>

=cut
