package Everything::AtomFeed;

use strict;
use warnings;
use POSIX ();

use Everything::Markup;
use Everything::Dates;
use Everything::Globals;

=head1 NAME

Everything::AtomFeed - Atom feeds of writeups and discussions

=head1 SYNOPSIS

  my $xml = Everything::AtomFeed->xml(title => 'New', id => $url, page => $url, self => $url, entries => \@nodes);
  my $xml = Everything::AtomFeed->by_user($user);

=head1 METHODS

Each returns text, not bytes: the response it goes out in encodes it.

=cut

# As much of an entry's text as goes in a feed. A text only a little longer isn't cut.
my $LENGTH = 1024;
my $LEEWAY = 96;

=head2 xml(%feed)

A whole feed:

=over

=item title, id

Readers know the feed by its id, so it doesn't change.

=item page, self

The addresses of the page it's the feed of, and of the feed itself.

=item entries

The nodes in it, as objects.

=item updated

When it last changed, as the database has it. Now, if that's left out.

=item note

Something to tell the reader: why there are no entries, say.

=item url_of

A function that gives an entry's address, which is also its id. Left out, it's the node's own.

=back

=cut

sub xml
{
  my ($class, %feed) = @_;
  my $APP = $class->APP;
  my ($title, $id, $page, $self, $note) = map { Everything::Markup->escape($_ // '') } @feed{qw(title id page self note)};
  my $updated = $feed{updated} ? Everything::Dates->iso($feed{updated}) : POSIX::strftime('%Y-%m-%dT%H:%M:%SZ', gmtime);

  return join '', qq{<?xml version="1.0" encoding="UTF-8"?>\n},
    qq{<feed xmlns="http://www.w3.org/2005/Atom" xml:base="https://everything2.com/">\n},
    qq{<title>$title</title>\n},
    ($note ? qq{<subtitle>$note</subtitle>\n} : ()),
    qq{<link rel="alternate" type="text/html" href="$page"/>\n},
    qq{<link rel="self" type="application/atom+xml" href="$self"/>\n},
    qq{<id>$id</id>\n},
    qq{<updated>$updated</updated>\n},
    (map { $class->_entry($_, $feed{url_of}) } @{$feed{entries}}),
    qq{</feed>\n};
}

=head2 by_user($user)

A user's latest writeups, or nothing if they haven't any.

=cut

sub by_user
{
  my ($class, $user) = @_;
  my $APP = $class->APP;
  my $csr = $class->DB->sqlSelectMany('writeup_id', 'node JOIN writeup ON node_id=writeup_id', 'author_user=' . int($user->node_id),
    'ORDER BY publishtime DESC LIMIT 6');
  my @writeups = grep { $_ && $_->type->title eq 'writeup' } map { $APP->node_by_id($_->[0]) } @{$csr->fetchall_arrayref};
  return unless @writeups;

  my $name = $APP->rewriteCleanEscape($user->title) =~ s/\+/%20/gr;   # as the ids have always had it
  return $class->xml(
    title   => $user->title . q{'s New Writeups},
    id      => "http://everything2.com/?node=New%20Writeups%20Atom%20Feed&foruser=$name",
    page    => "https://everything2.com/?node=Everything%20User%20Search&usersearch=$name",
    self    => "https://everything2.com/node/ticker/New+Writeups+Atom+Feed?foruser=$name",
    updated => $writeups[0]->NODEDATA->{publishtime},
    entries => \@writeups,
  );
}

=head2 host()

The site's address as the reader asked for it.

=cut

sub host { my ($class) = @_; return $ENV{HTTP_HOST} || $class->CONF->canonical_web_server || 'everything2.com' }

sub _entry
{
  my ($class, $node, $url_of) = @_;
  my $APP = $class->APP;
  my ($row, $author) = ($node->NODEDATA, $node->author);
  my $host = 'http://' . $class->host;

  my $url  = Everything::Markup->escape($url_of ? $url_of->($node) : $host . $APP->urlGen({}, 'noQuotes', $row));
  my $when = Everything::Dates->iso($row->{publishtime} || $row->{createtime}) // '';
  my $by   = $author->is_null ? '<name>Unknown</name>'
    : '<name>' . Everything::Markup->escape($author->title) . '</name><uri>' . Everything::Markup->escape('https://' . $class->host . $APP->urlGenNoParams($author->NODEDATA, 'noQuotes')) . '</uri>';

  return '<entry><title>' . Everything::Markup->escape($node->title) . '</title>'
    . qq{<link rel="alternate" type="text/html" href="$url"/><id>$url</id><author>$by</author>}
    . "<published>$when</published><updated>$when</updated>\n"
    . '<content type="html">' . Everything::Markup->escape($class->_text($row->{doctext} // '')) . "</content>\n</entry>\n";
}

# The start of a text, as HTML
sub _text
{
  my ($class, $text) = @_;
  my $APP = $class->APP;
  $text = Everything::Markup->paragraphs($text);

  my $more = '';
  if (length($text) > $LENGTH + $LEEWAY)
  {
    $text = substr $text, 0, $LENGTH;
    $text =~ s/\[[^\]]*$//;   # a link cut in half
    $text =~ s/\s+\w*$//;     # a word cut in half
    $more = '&hellip;';
  }

  $text = $APP->parseLinks(Everything::Markup->clean($text));
  $text =~ s/<a .*?(href=".*?").*?>/<a $1>/sg;   # only where it goes
  return $text . $more;
}

1;
