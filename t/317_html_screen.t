#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 317_html_screen.t
#
# Everything::Markup->clean decides which HTML a member's text keeps (#4953). A table of what
# goes in and what comes out, so a change to the allowed tags is a visible one.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::Markup;

initEverything('development-docker');
my $screen = sub { return Everything::Markup->clean($_[0]) };

# --- every tag writeups may use stays, bare ---------------------------------------
my @allowed = qw(abbr acronym b big blockquote center cite code dd del dl dt em
    h1 h2 h3 h4 h5 h6 i ins kbd li ol p pre q s samp small strike strong sub sup tt u ul var);
is($screen->("<$_>x</$_>"), "<$_>x</$_>", "<$_> stays") for @allowed;
is($screen->('<table><tr><td>x</td></tr></table>'), '<table><tr><td>x</td></tr></table>', 'so does a table');
like($screen->('a<br>b'), qr{\Aa<br ?/?>b\z}, 'and <br>');
like($screen->('a<hr width="50%">b'), qr{\Aa<hr width="50%" ?/?>b\z}, 'and <hr>, with its width');

# --- the attributes that go with them ------------------------------------------------
for my $kept (
    '<abbr title="World Wide Web" lang="en">WWW</abbr>',
    '<blockquote cite="source">x</blockquote>',
    '<ol start="3"><li>x</li></ol>',    # type is allowed too, but HTML::Defang drops it
    '<p align="center">x</p>',
    '<h2 align="right">x</h2>',
    '<table border="1" cellpadding="2" cellspacing="3" width="100%"><tr align="left" valign="top"><td colspan="2" rowspan="3">x</td></tr></table>',
) {
    # The screen may put attributes in another order
    my $sorted = sub { my ($t) = @_; $t =~ s{<(\w+) ([^>]*)>}{ my ($n, $a) = ($1, $2); "<$n " . join(' ', sort $a =~ /\w+="[^"]*"/g) . '>' }ge; return $t };
    is($sorted->($screen->($kept)), $sorted->($kept), "$kept stays");
}

# --- what never gets through -------------------------------------------------------
for my $case (
    [ '<script>alert(1)</script>',                 qr/<script/i,       'scripts' ],
    [ '<img src="x" onerror="alert(1)">',          qr/<img|onerror/i,  'images' ],
    [ '<iframe src="https://example.com"></iframe>', qr/<iframe/i,     'frames' ],
    [ '<a href="https://example.com">x</a>',       qr/<a\b|href/i,     'raw links (E2 has [links])' ],
    [ '<form action="/x"><input name="y"></form>', qr/<form|<input/i,  'forms' ],
    [ '<style>body{display:none}</style>',         qr/<style/i,        'style sheets' ],
    [ '<div class="x">y</div>',                    qr/<div|class=/i,   'layout tags' ],
    [ '<b onclick="alert(1)">x</b>',               qr/onclick/i,       'event handlers' ],
    [ '<p style="position:fixed">x</p>',           qr/style=/i,        'inline styles' ],
    [ '<b id="x" class="y">z</b>',                 qr/id=|class=/i,    'ids and classes' ],
) {
    my ($in, $never, $what) = @$case;
    unlike($screen->($in), $never, "no $what");
}
like($screen->('<b onclick="alert(1)">word</b>'), qr{<b>word</b>}, 'the tag and its text stay when an attribute goes');
like($screen->('<div>word</div>'), qr/word/, 'the text stays when a tag goes');

# --- loose ends --------------------------------------------------------------------
like($screen->('<b>never closed'), qr{<b>never closed.*</b>}s, 'an open tag is closed');
unlike($screen->('never opened</b>'), qr{</b>}, 'a stray closing tag goes');
is($screen->('plain [link] & text'), 'plain [link] & text', 'plain text and E2 links are left alone');
is($screen->("caf\x{e9} \x{2615}"), "caf\x{e9} \x{2615}", 'so are accents and symbols');
is($screen->(''), '', 'nothing stays nothing');

done_testing();
