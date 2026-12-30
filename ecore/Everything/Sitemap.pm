package Everything::Sitemap;

use strict;
use warnings;

use Digest::MD5 qw(md5);
use Everything::Links;
use Everything::Globals;

=head1 NAME

Everything::Sitemap - what search engines are told is here, and when each page last changed

=head1 SYNOPSIS

  my $files = Everything::Sitemap->each_file(sub { my ($number, $xml) = @_; ... });
  my $xml   = Everything::Sitemap->index($files);

=head1 DESCRIPTION

C<cron/cron_generate_sitemap.pl> makes the sitemap each night. It lists the home page, then in the order they were
made: every writeup, every e2node that has one, and everybody who wrote one.

There are more than 800,000, so nothing here loads a node. A batch takes four queries, and the date a writeup was
last edited comes from the index on it, because reading its row means reading its text.

=cut

our $PER_FILE  = 50_000;    # the most a file may have
our $PER_BATCH = 1_000;

my $NAMESPACE = 'xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"';

=head1 METHODS

=head2 each_file($do)

Calls C<< $do->($number, $xml) >> with each file of the sitemap, and returns how many there were: none if there's
nothing to list but the home page, which means that something is wrong.

=cut

sub each_file {
    my ($class, $do) = @_;
    local $class->DB->getDatabaseHandle->{RaiseError} = 1;    # rather no new sitemap than one with pages missing

    my $ids = $class->_ids;
    return 0 unless @$ids;
    unshift @$ids, $class->CONF->default_guest_node;

    my ($number, @entries, %listed) = (0);
    my $edited = $class->_edited;
    while (my @batch = splice(@$ids, 0, $PER_BATCH)) {
        # Nodes can share an address: one member's writeups with the same title, two e2nodes with one
        push @entries, map { $_->[1] } grep { !$listed{ substr(md5($_->[0]), 0, 8) }++ } $class->_entries(\@batch, $edited);
        while (@entries >= $PER_FILE) { $do->(++$number, $class->_file(splice(@entries, 0, $PER_FILE))) }
    }
    $do->(++$number, $class->_file(@entries)) if @entries;
    return $number;
}

=head2 xml_for(@node_ids)

A file with only these.

=cut

sub xml_for {
    my ($class, @node_ids) = @_;
    return $class->_file(map { $_->[1] } $class->_entries(\@node_ids, $class->_edited(@node_ids)));
}

=head2 index($files)

The list of the files, which is what search engines ask for.

=cut

sub index {    ## no critic (ProhibitBuiltinHomonyms)
    my ($class, $files) = @_;
    my $site = $class->CONF->site_url;
    my (undef, undef, undef, $day, $month, $year) = localtime;
    my $today = sprintf '%04d-%02d-%02d', $year + 1900, $month + 1, $day;
    return qq|<?xml version="1.0" encoding="UTF-8"?>\n<sitemapindex $NAMESPACE>|
        . join('', map { "<sitemap>\n  <loc>$site/sitemap/$_.xml</loc>\n  <lastmod>$today</lastmod>\n</sitemap>\n" } 1 .. $files)
        . '</sitemapindex>';
}

sub _file {
    my ($class, @entries) = @_;
    return qq|<?xml version="1.0" encoding="UTF-8"?>\n<urlset $NAMESPACE>| . join('', @entries) . '</urlset>';
}

sub _ids {
    my ($class) = @_;
    return $class->DB->getDatabaseHandle->selectcol_arrayref(
        'SELECT writeup_id AS node_id FROM writeup
         UNION DISTINCT SELECT nodegroup_id FROM nodegroup JOIN writeup ON writeup_id = nodegroup.node_id JOIN e2node ON e2node_id = nodegroup_id
         UNION DISTINCT SELECT author_user FROM writeup JOIN node ON node_id = writeup_id JOIN user ON user_id = author_user
         ORDER BY node_id ASC') || [];
}

# When each document was last edited, by its id, if it has been since that's been kept. Of all of them, or of these
# and the writeups in them.
sub _edited {
    my ($class, @ids) = @_;
    my $dbh  = $class->DB->getDatabaseHandle;
    my $list = join ',', map { int } @ids;
    my $from = @ids
        ? "document WHERE (document_id IN ($list) OR document_id IN (SELECT node_id FROM nodegroup WHERE nodegroup_id IN ($list))) AND"
        : 'document FORCE INDEX (edittime) WHERE';
    my $csr = $dbh->prepare("SELECT document_id, edittime FROM $from edittime > '1990-01-01'", { mysql_use_result => 1 });
    $csr->execute;
    my %edited;
    while (my $row = $csr->fetchrow_arrayref) { $edited{$row->[0]} = substr($row->[1], 0, 10) }
    return \%edited;
}

# [ address, XML ] for each of these that has something to say when it last changed, and for the home page
sub _entries {
    my ($class, $ids, $edited) = @_;
    my $dbh  = $class->DB->getDatabaseHandle;
    my $list = join ',', map { int } @$ids;

    my %row = %{ $dbh->selectall_hashref(
        "SELECT n.node_id, n.title, n.type_nodetype, author.title AS author_title, DATE(n.createtime) AS made
         FROM node n LEFT JOIN node author ON author.node_id = n.author_user WHERE n.node_id IN ($list)", 'node_id') || {} };

    # An e2node changed when one of its writeups did
    my %changed;
    foreach my $writeup (@{ $dbh->selectall_arrayref(
        "SELECT nodegroup_id, writeup_id, DATE(createtime) FROM nodegroup JOIN writeup ON writeup_id = nodegroup.node_id
         JOIN node ON node.node_id = writeup_id WHERE nodegroup_id IN ($list)") || [] }) {
        my ($e2node, $id, $made) = @$writeup;
        my $date = $edited->{$id} || $made;
        $changed{$e2node} = $date if $date gt ($changed{$e2node} // '');
    }

    # A profile did when they published, not when they signed in
    foreach my $member (@{ $dbh->selectall_arrayref(
        "SELECT author_user, DATE(MAX(publishtime)) FROM node JOIN writeup ON writeup_id = node_id
         WHERE author_user IN ($list) GROUP BY author_user") || [] }) {
        $changed{$member->[0]} = $member->[1];
    }

    my @entries;
    my $site = $class->CONF->site_url;
    foreach my $id (@$ids) {
        my $row = $row{$id} or next;
        $row->{type} = $class->DB->getType($row->{type_nodetype}) or next;
        my $date = $row->{type}{title} eq 'writeup' ? $edited->{$id} || $row->{made} : $changed{$id};
        next unless $date || Everything::Links->is_front_page($id);

        my $address = Everything::Links->is_front_page($id) ? '/' : Everything::Links->path(
            type => $row->{type}{title}, title => $row->{title}, node_id => $id, author => $row->{author_title}, by_title => $row->{type}{restrictdupes});
        my $loc = $site . $address =~ s/&/&amp;/gr =~ s/</&lt;/gr =~ s/>/&gt;/gr;
        push @entries, [ $address, "<url>\n  <loc>$loc</loc>\n" . ($date ? "  <lastmod>$date</lastmod>\n" : '') . "</url>\n" ];
    }
    return @entries;
}

1;
