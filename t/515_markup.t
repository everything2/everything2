#!/usr/bin/perl -w
# Everything::Markup: escaping, paragraphs, tables and how much text there is. What it lets members
# use is in t/317.

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use Test::More;
use Everything;
use Everything::Markup;

my $M = 'Everything::Markup';

subtest 'text as HTML' => sub {
    is($M->escape('<b> & "x" [y]'), '&lt;b&gt; &amp; &quot;x&quot; [y]', 'the characters HTML uses');
    is($M->escape('[y]', 1), '&#91;y&#93;', 'and brackets, when asked');
    is($M->escape('&amp;'), '&amp;amp;', 'an entity is text too');
    is($M->escape(0), '0', 'a zero is a zero');
    is($M->escape(undef), '', 'nothing is nothing');
    is($M->escape_outside_links('<i> [a<b>|c] >'), '&lt;i&gt; [a<b>|c] &gt;', 'a link keeps its own');
};

subtest 'paragraphs' => sub {
    is($M->paragraphs("a\n\nb\nc"), "<p>a</p>\n\n<p>b<br>c</p>", 'from blank lines, with a break for each other line');
    is($M->paragraphs("<p>a\n\nb"), "<p>a\n\nb", 'text that has some is left alone');
    is($M->paragraphs("a<br>\n\nb"), "a<br>\n\nb", 'and so is text with breaks');
    is($M->paragraphs("<pre class=x>a\n\nb</pre>"), "<pre class=x>a\n\nb</pre>", 'the lines in <pre> stay');
    is($M->paragraphs("a\n\n<ul>\n<li>b\n</ul>"), "<p>a</p>\n\n<ul>\n<li>b\n</ul>", 'and in a list');
    is($M->paragraphs("<ul>\n<li>a\n</ul>\n\nb"), "<ul>\n<li>a\n</ul>\n\n<p>b</p>", 'which is no paragraph itself');
    is($M->paragraphs(undef), '<p></p>', 'no text at all');
};

subtest 'tables' => sub {
    my $good = '<table><tr><td>a</td></tr></table>';
    is($M->tables($good), $good, 'a good one is left alone');
    my $shown = $M->tables('<table class="x"><td>a</td></table>');
    like($shown, qr{^<p><strong>Table formatting error: td inside table</strong></p>}, 'a bad one says what is wrong');
    like($shown, qr{&lt;table class=&quot;x&quot;&gt;}, 'and shows its tags');
    unlike($shown, qr{<(?:table|td)}, 'as text');
};

subtest 'how much a reader would see' => sub {
    is($M->visible_length($_->[0]), $_->[1], $_->[2]) for
        ['<p>abc</p>', 3, 'not the tags'], ['a<!-- bcd -->e', 2, 'or comments'], [' a  &nbsp; b ', 3, 'or extra spaces'],
        ['<p>&nbsp;</p><br>', 0, 'so this is blank'], ['0', 1, 'and this is not'], [undef, 0, 'nothing is blank'];
};

done_testing();
