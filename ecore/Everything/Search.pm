package Everything::Search;

use strict;
use warnings;

use Everything::Globals;

# A search lists the e2node or the debate that one of these is in, so its title would only take a better one's place
our %NOT_LISTED = map { $_ => 1 } qw(writeup debatecomment);

=head1 NAME

Everything::Search - finding nodes by the words in their titles

=head1 SYNOPSIS

  my $rows = Everything::Search->titles('coffee and tea');
  my $rows = Everything::Search->titles('cofee', sounds_like => 1);

=head1 DESCRIPTION

The words of every node's title are in the C<searchwords> table, one row each. A word is trimmed there (plurals, a
doubled last letter and so on), and so are the words that are searched for.

=head1 METHODS

=head2 titles($words, %options)

The nodes with any of these words in their title, the ones with the most of them first: a reference to a list of rows
of the C<node> table, each with its C<type>. They aren't whole nodes, so load the one you need more of. There are at
most C<search_row_limit> of them, of every type and whoever may read them: C<may_show> says which to show.

With C<sounds_like>, also the ones with a word that sounds the same, after the ones with the word itself.

=cut

sub titles {
    my ($class, $words, %options) = @_;

    my $ignored = $class->CONF->nosearch_words;
    my @words = grep { length($_) > 1 && !exists $ignored->{$_} } $class->words($words);
    return [] unless @words;

    my $dbh    = $class->DB->getDatabaseHandle;
    my @quoted = map { $dbh->quote($_) } @words;
    my @sounds = map { $class->_sound($_) } @words;

    my $score = join ' + ', map { "(sw.word = $_)" } @quoted;
    my $where = 'sw.word IN (' . join(', ', @quoted) . ')';
    if ($options{sounds_like}) {
        $score = "2 * ($score) + " . join ' + ', map { "(sw.soundex_value = $_)" } @sounds;
        $where = 'sw.soundex_value IN (' . join(', ', @sounds) . ')';
    }

    my $ids = $dbh->selectcol_arrayref(
        "SELECT sw.node_id, SUM($score) AS search_ranking FROM searchwords sw WHERE $where"
        . ' GROUP BY sw.node_id ORDER BY search_ranking DESC LIMIT ' . int($class->CONF->search_row_limit));

    return $class->_rows($ids || []);
}

=head2 may_show($row, $user)

Whether a search may list this one of C<titles> for $user. The row has only what the node table does. For most types
that's all it takes, so a node is loaded only when its type has a rule of its own.

=cut

sub may_show {
    my ($class, $row, $user) = @_;
    my $type = $row->{type}{title} // '';
    return 0 if $NOT_LISTED{$type};
    return 0 if $type eq 'draft' && $user->is_guest;    # they read none

    my $kind = $Everything::FACTORY->{node}->available($type) or return 0;
    return $class->DB->canReadNode($user->NODEDATA, $row) ? 1 : 0 if $kind->can('can_read_node') == Everything::Node->can('can_read_node');

    my $node = $class->APP->node_by_id($row->{node_id});
    return 0 unless $node && $node->can_read_node($user);
    return $user->is_admin || $user->has_role($class->DB->getNodeById($node->NODEDATA->{restricted})) ? 1 : 0 if $type eq 'debate';
    return 1;
}

=head2 add_title($node_id, $title)

=head2 remove_title($node_id, $title)

=head2 change_title($node_id, $from, $to)

Keep a node findable by the words in its title. L<Everything::NodeBase> does this when it makes, deletes or updates
one, so only code that writes a title or a type some other way needs them. Ask C<lists> first: C<<
Everything::Search->lists('writeup') >> is 0, because a search never shows one.

=cut

sub lists {
    my ($class, $type) = @_;
    return $NOT_LISTED{$type} ? 0 : 1;
}

sub add_title {
    my ($class, $node_id, $title) = @_;
    $class->add_words($node_id, $class->words($title));
    return 1;
}

sub remove_title {
    my ($class, $node_id, $title) = @_;
    $class->_remove($node_id, $class->words($title));
    return 1;
}

sub change_title {
    my ($class, $node_id, $from, $to) = @_;
    my %from = map { $_ => 1 } $class->words($from);
    my %to   = map { $_ => 1 } $class->words($to);
    $class->_remove($node_id, grep { !$to{$_} } keys %from);
    $class->add_words($node_id, grep { !$from{$_} } keys %to);
    return 1;
}

=head2 words($text)

The words of a title or a search, as they are in the table: each one once, without tags and punctuation, trimmed, at
most twenty letters. A slash is a word of its own.

=cut

sub words {
    my ($class, $text) = @_;
    return unless $text;
    $text = lc($text);

    $text =~ s/\<.*\>//g;
    $text =~ s|/| / |g;
    $text =~ s/\s{2,}/ /g;
    $text =~ s/^\s+//;
    $text =~ s/\s+$//;

    # punctuation next to a letter or a digit
    $text =~ s/(\w)[^\w\s_]+/$1/g;
    $text =~ s/[^\w\s_]+(\w)/$1/g;

    my @words = map { substr($_, 0, 20) } split(/\s/, $text);
    @words = map { $class->_trim($_) } @words if $class->CONF->clean_search_words_aggressively;
    my %seen;
    return grep { length && !$seen{$_}++ } @words;
}

=head2 add_words($node_id, @words)

Words that the node hasn't got yet, as C<words> gives them.

=cut

sub add_words {
    my ($class, $node_id, @words) = @_;
    foreach my $word (@words) {
        $class->DB->sqlInsert('searchwords', { word => $word, node_id => $node_id, -soundex_value => $class->_sound($word) });
    }
    return;
}

# By word, which is what the table's index starts with: by node_id alone it would read all of it. The column takes
# "cafe" and "caf\x{e9}" for the same word, and a title can have both, so they're compared letter by letter as well.
sub _remove {
    my ($class, $node_id, @words) = @_;
    return unless @words;
    my $words = join ', ', map { $class->DB->quote($_) } @words;
    $class->DB->sqlDelete('searchwords', "word IN ($words) AND word COLLATE utf8mb4_bin IN ($words) AND node_id=" . int($node_id));
    return;
}

# The nodes' rows, in the order of the ids
sub _rows {
    my ($class, $ids) = @_;
    return [] unless @$ids;

    my $DB  = $class->DB;
    my $row = $DB->getDatabaseHandle->selectall_hashref(
        'SELECT * FROM node WHERE node_id IN (' . join(', ', map { int } @$ids) . ')', 'node_id');

    my @rows;
    foreach my $id (@$ids) {
        my $found = $row->{$id} or next;    # the words of a node that's gone
        $found->{type} = $DB->getType($found->{type_nodetype}) or next;
        push @rows, $found;
    }
    return \@rows;
}

# How a word sounds, for SQL. The column has ten characters and SOUNDEX() gives more for a long word, so the first ten
# are what's stored and what's compared.
sub _sound {
    my ($class, $word) = @_;
    return 'LEFT(SOUNDEX(' . $class->DB->quote($word) . '), 10)';
}

# A word without its ending. The order matters: each rule works on what the ones before it left.
sub _trim {
    my ($class, $word) = @_;

    # -ed
    $word =~ s/ssed$/ss/i;
    $word =~ s/ied$/y/i;
    $word =~ s/([cs])ed$/$1e/i;
    $word =~ s/([aeiou]{2}[^aeiou])ed$/$1/i;
    $word =~ s/([^aeiou]{2}[aeiou][^aeiou])ed$/$1/i;
    $word =~ s/([aeiou]{1}[^aeiou])ed$/$1e/i;
    $word =~ s/([^aeiou]{2})ed$/$1/i;

    # plurals
    $word =~ s/(.{2,})ies$/$1y/i;
    $word =~ s/(.*[^eius])s$/$1/i;
    $word =~ s/sses$/ss/i;
    $word =~ s/([cs]h)es$/$1/i;
    $word =~ s/(.*)es$/$1e/i;

    # a doubled last letter
    $word =~ s/([^lsaeiou])\1$/$1/;

    return $word;
}

1;
