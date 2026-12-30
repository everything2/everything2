package Everything::Links;

use strict;
use warnings;
use Everything::Globals;
use Everything::Markup;
use URI::Escape ();

=head1 NAME

Everything::Links - the addresses of nodes, and the [links] members write

=head1 SYNOPSIS

  my $path = Everything::Links->path(type => 'e2node', title => 'C++');            # /title/C%2B%2B
  my $url  = Everything::Links->with_query($page->path, { user => $name });        # ?user=...
  my $html = Everything::Links->in_text('See [tea|this]');

=head1 DESCRIPTION

A node object knows its own address: C<< $node->path >>, and C<< $node->canonical_url >> for the one search engines
are told. F<react/components/LinkNode.js> makes the same ones in the browser, and
C<Everything::HTML::_recover_route_params_from_request_uri> reads them back, so a change here is a change to all three
(F<t/103> and F<t/440> check them).

=head1 METHODS

=head2 path(%node)

The address of a node with this C<type>, C<title>, C<author> (their name) and C<node_id>. Most types go by their id;
C<by_title> says that it's a type where every title is different, so it can go by that.

=cut

sub path
{
  my ($class, %node) = @_;
  my ($type, $title) = map { $_ // '' } @node{qw(type title)};
  my $by_id = '/node/' . ($node{node_id} // '');

  # Browsers take a last part of "." or ".." for a folder
  return $by_id if $title =~ /\A\.\.?\z/;
  return '/title/' . $class->escape($title) if $type eq 'e2node';
  return '/user/' . $class->escape($title) if $type eq 'user';
  if ($type eq 'writeup' || $type eq 'draft')
  {
    return $by_id if !defined $node{author};   # a few very old ones have none
    $title =~ s/ \([^\)]*\)$// if $type eq 'writeup';   # its writeup type
    return '/user/' . $class->escape($node{author}) . '/writeups/' . $class->escape($title);
  }
  return "/node/$type/" . $class->escape($title) if $node{by_title} && $type && $title;
  return $by_id;
}

=head2 escape($text)

A title as a part of an address: escaped once, with C<+> for a space where that reads well.

=cut

sub escape
{
  my ($class, $text) = @_;
  # Not for a space at either end or next to another, where a + looks odd
  return $class->escape_value($text) =~ s/(?<!^)(?<!\%20)\%20(?!$)(?!\%20)/+/gsr;
}

=head2 escape_value($text)

As a value in an address.

=cut

sub escape_value
{
  my ($class, $text) = @_;
  $text //= '';
  utf8::encode($text) if utf8::is_utf8($text);   # some titles come as bytes already, and mustn't be encoded twice
  return URI::Escape::uri_escape($text);
}

=head2 with_query($path, \%params)

=cut

sub with_query
{
  my ($class, $path, $params) = @_;
  my $query = join '&', map { $class->escape_value($_) . '=' . $class->escape_value($params->{$_}) } sort keys %$params;
  return length $query ? "$path?$query" : $path;
}

=head2 to($node)

A link to it, as HTML.

=cut

sub to
{
  my ($class, $node) = @_;
  return '<a href="' . $node->path . '">' . Everything::Markup->escape($node->title) . '</a>';
}

=head2 is_front_page($node_id)

Whether it's one of the two pages that the site's address itself shows: one for guests, one for members.

=cut

sub is_front_page
{
  my ($class, $node_id) = @_;
  return $node_id && ($node_id == $class->CONF->default_guest_node || $node_id == $class->CONF->default_node) ? 1 : 0;
}

=head2 in_text($text)

HTML with its C<[links]> as links. What they can look like:

  [tea]  [tea|this]                      to an e2node, with other words
  [tea[by root]]  [tea[by root]|this]    to one writeup in it
  [root[user]]                           to a node of another type
  [title[123]]                           to a comment in a discussion
  [https://example.com|there]            to another site

F<react/components/Editor/E2HtmlSanitizer.js> has the same for the pages.

=cut

sub in_text
{
  my ($class, $text) = @_;
  return '' if !defined $text;

  # Brackets inside a tag (in an attribute's value, say) aren't links. A link may still have tags in it, as
  # [node|<abbr title="...">text</abbr>] does.
  $text =~ s{(<[A-Za-z/](?:[^<>"']|"[^"]*"|'[^']*')*>)}{ $1 =~ s/\[/&#91;/gr =~ s/\]/&#93;/gr }ge;

  my $address = qr{https?://[^\]\|\[<>"]+};
  $text =~ s!\[\s*($address)\|\s*([^\]\|\[]+)?\]!_external($1, $2 // '&#91;link&#93;')!ge;
  $text =~ s!\[\s*($address)\]!_external($1, $1)!ge;

  # Any text, then perhaps more in brackets of its own: a closing bracket or pipe that was forgotten is forgiven
  $text =~ s!\[([^[\]]*(?:\[[^\]|]*[\]|][^[\]]*)?)]!$class->_internal($1)!ge;
  return $text;
}

sub _external
{
  my ($address, $words) = @_;
  return qq{<a href="$address" rel="nofollow" class="externalLink">$words</a>};
}

sub _internal
{
  my ($class, $link) = @_;
  my ($target, $words) = split /\s*[|\]]+/, $link;
  $target //= '';
  $words = $target if ($words // '') =~ /^\s*$/;
  $target =~ s/\s+/ /g;

  my ($href, $title);
  if ($target =~ /\[/)
  {
    ($title, my $of) = split /\s*[[\]]/, $target;
    $words = $title if $words eq $target;
    $href  = $class->_typed($title, $of);
    $title =~ s/"/&quot;/g;
  }
  else
  {
    $href  = '/title/' . $class->escape($target);
    $title = $target =~ s/"/''/gr;
  }
  return qq{<a href="$href" title="$title" class='populated' >$words</a>};
}

# Where [title[of]] goes
sub _typed
{
  my ($class, $title, $of) = @_;
  $title = $class->escape($title);
  my ($type, $author) = map { s/^\s+|\s+$//gr } map { $_ // '' } (split /\bby\b/, $of // '')[0, 1];
  return "/node/debate/$title#debatecomment_$type" if $type =~ /^\d+$/;

  if ($type =~ /^(?:e2node|node|writeup|draft)?$/ || !$class->DB->getType($type))
  {
    my $user = length $author ? $class->APP->node_by_name($author, 'user') : undef;
    return "/title/$title#" if !$user;
    # Their name as they write it: the part after # is case-sensitive
    return "/title/$title?author_id=" . $user->node_id . '#' . Everything::Markup->escape($user->title);
  }
  return ($type eq 'user' ? '/user/' : '/node/' . $class->escape($type) . '/') . $title;
}

=head2 as_text($node_id)

The other way round: a C<[link]> to it. Titles are shared between types ("root" can be a user and an e2node), so all
but an e2node say which they are, and a writeup goes by its e2node and author.

=cut

sub as_text
{
  my ($class, $node_id) = @_;
  my $node = $node_id && $class->APP->node_by_id($node_id) or return '';
  my ($type, $title) = ($node->type->title, $node->title);
  return "[$title]" if $type eq 'e2node';
  if ($type eq 'writeup')
  {
    my ($parent, $author) = ($node->parent, $node->author);
    return '[' . $parent->title . '[by ' . $author->title . "]|$title]" if !$parent->is_null && !$author->is_null;
  }
  return "[$title\[$type]]";
}

=head2 short($node_id)

A short address for it, to share: C<https://everything2.com/s/...>.

=head2 from_short($code)

The node_id that the last part of one stands for, or undef.

=cut

# Without the ones that look alike
my @DIGITS = qw(a c d e f h k m n o r s t u w x z A B C D E F G H J K L M N P Q R T U V W X Y Z 2 3 4 7 8 9);
my %VALUE  = map { $DIGITS[$_] => $_ } 0 .. $#DIGITS;

sub short
{
  my ($class, $node_id) = @_;
  my $code = '';
  while ($node_id)
  {
    $code = $DIGITS[$node_id % @DIGITS] . $code;
    $node_id = int($node_id / @DIGITS);
  }
  return 'https://' . $class->CONF->canonical_web_server . "/s/$code";
}

sub from_short
{
  my ($class, $code) = @_;
  my $node_id = 0;
  foreach my $digit (split //, $code // '')
  {
    return if !exists $VALUE{$digit};
    $node_id = $node_id * @DIGITS + $VALUE{$digit};
  }
  return $node_id || undef;
}

1;
