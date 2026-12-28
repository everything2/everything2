package Everything::Search;

use strict;
use warnings;

use Everything::Globals;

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
most C<search_row_limit> of them, of every type and whoever may read them: which to show is the caller's to decide.

With C<sounds_like>, also the ones with a word that sounds the same, after the ones with the word itself.

=cut

sub titles {
    my ($class, $words, %options) = @_;

    my $ignored = $class->CONF->nosearch_words;
    my @words = grep { length($_) > 1 && !exists $ignored->{$_} } $class->_words($words);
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

=head2 add_title($node_id, $title)

Makes a node findable by the words in its title. L<Everything::NodeBase> does this for each new node.

=cut

sub add_title {
    my ($class, $node_id, $title) = @_;

    my %word = map { $_ => 1 } $class->_words($title);
    foreach my $word (keys %word) {
        $class->DB->sqlInsert('searchwords', { word => $word, node_id => $node_id, -soundex_value => $class->_sound($word) });
    }
    return 1;
}

=head2 remove_title($node_id)

The opposite, for a node that's deleted.

=cut

sub remove_title {
    my ($class, $node_id) = @_;
    return $class->DB->sqlDelete('searchwords', 'node_id=' . int($node_id));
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

# The words of a title or a search, as they are in the table: without tags and punctuation, trimmed, at most twenty
# letters. A slash is a word of its own.
sub _words {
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
    return @words unless $class->CONF->clean_search_words_aggressively;
    return map { $class->_trim($_) } @words;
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
