package Everything::Markup;

use strict;
use warnings;
use HTML::Defang;
use HTML::Scrubber;

=head1 NAME

Everything::Markup - the HTML members write: what they may use, and turning text into it

=head1 SYNOPSIS

  my $html = Everything::Markup->paragraphs(Everything::Markup->clean($writeup->doctext));
  my $xml  = '<title>' . Everything::Markup->escape($title) . '</title>';

=head1 DESCRIPTION

Pages show writeups with F<react/components/Editor/E2HtmlSanitizer.js>, which has the same rules. These are for what
the server writes itself (feeds, the writeup backup) and for what's cleaned before it's stored. None of them makes
links of C<[brackets]>.

=head1 METHODS

=head2 clean($text)

Without any tag or attribute a member may not use, and with the tags left open closed.

=cut

# The attributes each tag may have
my %ALLOWED = (
  (map { $_ => [] } qw(b big br caption center cite code dd del dl dt em i ins kbd li pre s samp small strike strong
    sub sup tbody thead tt u var)),
  (map { $_ => ['align'] } qw(h1 h2 h3 h4 h5 h6 p)),
  (map { $_ => [qw(lang title)] } qw(abbr acronym)),
  (map { $_ => ['cite'] } qw(blockquote q)),
  (map { $_ => [qw(rowspan colspan align valign height width)] } qw(td th)),
  hr    => ['width'],
  ol    => [qw(type start)],
  ul    => ['type'],
  table => [qw(cellpadding border cellspacing cols frame width)],
  tr    => [qw(align valign)],
);

sub clean
{
  my ($class, $text) = @_;
  my $scrubber = HTML::Scrubber->new;
  $scrubber->rules(map { my $tag = $_; ($tag => { '*' => 0, map { $_ => 1 } @{$ALLOWED{$tag}} }) } keys %ALLOWED);
  return HTML::Defang->new(fix_mismatched_tags => 1, delete_defang_content => 1)->defang($scrubber->scrub($text));
}

=head2 escape($text, $brackets)

As text in HTML or XML, with C<&>, C<< < >>, C<< > >> and C<"> as entities. With C<$brackets>, C<[> and C<]> too, so
that nothing in it is a link.

=cut

sub escape
{
  my ($class, $text, $brackets) = @_;
  $text //= '';
  $text =~ s/&/&amp;/g;
  $text =~ s/</&lt;/g;
  $text =~ s/>/&gt;/g;
  $text =~ s/"/&quot;/g;
  $text =~ s/([\[\]])/'&#' . ord($1) . ';'/ge if $brackets;
  return $text;
}

=head2 escape_outside_links($text)

C<< < >> and C<< > >> as entities, except in C<[brackets]>: for text that may have links and no HTML.

=cut

sub escape_outside_links
{
  my ($class, $text) = @_;
  $text =~ s/(\[.*?\]|>)/$1 eq '>' ? '&gt;' : $1/egs;
  $text =~ s/(\[.*?\]|<)/$1 eq '<' ? '&lt;' : $1/egs;
  return $text;
}

=head2 paragraphs($text)

Text without a C<< <p> >> or a C<< <br> >> gets them from its line breaks: a blank line starts a paragraph. The lines
in lists, tables and C<< <pre> >> stay as they are. C<breakTags> in E2HtmlSanitizer.js is the same.

=cut

sub paragraphs
{
  my ($class, $text) = @_;
  $text //= '';
  return $text if $text =~ /<\/?p[ >]/i || $text =~ /<br/i;

  my $kept = '<e2 newline placeholder>';
  foreach my $tag (qw(pre ol ul dl table))
  {
    while ($text =~ /<$tag((.*?)\n(.*?))<\/$tag/si)
    {
      my $inside = $1 =~ s/\n/$kept/gr;
      $text =~ s/<$tag((.*?)\n(.*?))<\/$tag/<$tag$inside<\/$tag/si;
    }
  }

  $text =~ s/^\s*//g;
  $text =~ s/\s*$//g;
  $text =~ s/\n/<br>/g;
  $text =~ s/\s*<br>\s*<br>/<\/p>\n\n<p>/g;
  $text = "<p>$text</p>";
  my $blocks = 'pre|center|li|ol|ul|h1|h2|h3|h4|h5|h6|blockquote|dd|dt|dl|p|table|td|tr|th|tbody|thead';
  $text =~ s/<p><($blocks)/<$1/g;
  $text =~ s/<\/($blocks)><\/p>/<\/$1>/g;
  return $text =~ s/$kept/\n/gr;
}

=head2 tables($text)

If the tables in it aren't put together right, it says so and shows their tags, so that the author will mend them.

=cut

sub tables
{
  my ($class, $text) = @_;
  my $problem = $class->table_problem($text) or return $text;
  $text =~ s{<(/?(?:table|tr|td|th|thead|tbody)(?:\s[^>]*|))>}{_table_tag($1)}ige;
  return "<p><strong>Table formatting error: $problem</strong></p>$text";
}

sub _table_tag
{
  my ($tag) = @_;
  my $shown = '<strong><small>&lt;' . __PACKAGE__->escape($tag) . '&gt;</small></strong>';
  return $tag =~ m{^/} ? "</div>$shown" : qq{$shown<div style="margin-left: 16px; border: dashed 1px grey">};
}

=head2 table_problem($text)

What's wrong with the first table that is, or ''.

=cut

sub table_problem
{
  my ($class, $text) = @_;
  my @open;
  foreach my $tag (map { lc } $text =~ m{<(/?(?:table|tr|th|td|tbody|thead))[\s>]}ig)
  {
    my $in = $open[-1] // '';
    if ($tag =~ m{^/(.*)})
    {
      return "$in closed with $tag" if (pop @open // '') ne $1;
      next;
    }
    push @open, $tag;
    return "$tag inside $in" if "$in$tag" !~ /^(table(tr|thead|tbody)?|(tbody|thead)tr|tr(td|th)|(td|th)table)$/;
  }
  return @open ? 'Unclosed table elements: ' . join(', ', @open) : '';
}

=head2 visible_length($text)

How much of it a reader would see: the length without tags, comments, and spaces at the ends or repeated. 0 is blank,
whatever tags it has.

=cut

sub visible_length
{
  my ($class, $text) = @_;
  $text //= '';
  $text =~ s/<!--.*?-->//gs;
  $text =~ s/<[^>]*>//g;
  $text =~ s/&nbsp;|&#160;|&#xa0;|\x{A0}/ /gi;
  $text =~ s/\s+/ /g;
  $text =~ s/^ | $//g;
  return length $text;
}

1;
