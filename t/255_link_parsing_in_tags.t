#!/usr/bin/perl
# [links] are made from text only. Brackets inside a tag (in an attribute value) stay as they are,
# while links in text, including pipelinks whose display carries inline markup, work as before.
# Recent Registry Entries ships screened HTML, which the page renders (links included) itself.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;

initEverything 'everything';

# Every tag in the output, and whether any of them holds another tag inside it
sub tags_in { my ($html) = @_; return $html =~ m{<[A-Za-z/](?:[^<>"']|"[^"]*"|'[^']*')*>}g }
sub tag_inside_attribute { my ($html) = @_; return scalar grep { /=\s*"[^"]*</ } tags_in($html) }

subtest 'brackets inside a tag stay in the tag' => sub {
    for my $in (
        '<abbr title="[http://example.com| hover text]">t</abbr>',
        '<abbr title="[http://example.com/a b]">t</abbr>',
        '<abbr title="see [tomato]">t</abbr>',
    ) {
        my $out = $APP->parseLinks($in);
        ok( !tag_inside_attribute($out), "no link made inside the attribute of $in" ) or diag $out;
        like( $out, qr{^<abbr title="[^"<>]*">t</abbr>$}, 'the tag is unchanged apart from entities' ) or diag $out;
    }
    my $plain = $APP->parseAsPlainText('<abbr title="[http://example.com| hover text]">t</abbr>');
    ok( !tag_inside_attribute($plain), 'parseAsPlainText makes no link there either' ) or diag $plain;
};

subtest 'links in text are unchanged' => sub {
    like( $APP->parseLinks('a [tomato] b'), qr{a <a href="/title/tomato"[^>]*>tomato</a> b}, 'an internal link' );
    like( $APP->parseLinks('[http://example.com|a site]'),
        qr{<a href="http://example.com" rel="nofollow" class="externalLink">a site</a>}, 'a pipelinked external link' );
    like( $APP->parseLinks('[http://example.com]'),
        qr{<a href="http://example.com" rel="nofollow" class="externalLink">http://example.com</a>}, 'a bare external link' );
    like( $APP->parseLinks('[tomato|<abbr title="a fruit">red thing</abbr>]'),
        qr{<a href="/title/tomato"[^>]*><abbr title="a fruit">red thing</abbr></a>}, 'a pipelink whose display has inline markup' );
    like( $APP->parseLinks('<b>[tomato]</b>'), qr{<b><a href="/title/tomato"[^>]*>tomato</a></b>}, 'a link inside markup' );
};

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

subtest 'Recent Registry Entries ships screened HTML for the page to render' => sub {
    my $registry = $DB->getNode( 'Favorite Programming Language', 'registry' );
    my $member   = $DB->getNode( 'normaluser12', 'user' );
    plan skip_all => 'no registry or member in dev' unless $registry && $member;
    my $taken = $DB->sqlSelect( 'COUNT(*)', 'registration',
        "for_registry = $registry->{node_id} AND from_user = $member->{node_id}" );
    plan skip_all => 'normaluser12 already has an entry in that registry' if $taken;

    my $data     = '<abbr title="[http://example.com| hover text]">Perl</abbr> [tomato]';
    my $comments = "<script>x()</script>written in [tomato|<abbr title=\"a fruit\">red</abbr>]";
    $DB->{dbh}->do( 'INSERT INTO registration (for_registry, from_user, data, comments, in_user_profile) VALUES (?,?,?,?,0)',
        {}, $registry->{node_id}, $member->{node_id}, $data, $comments );

    my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$member->{title}|$member->{passwd}");
    my $res  = $test->request( HTTP::Request::Common::GET( '/api/recent_registry_entries', Cookie => $cookie ) );
    my $body = eval { decode_json( $res->content ) } || {};
    my ($entry) = grep { $_->{registry}{node_id} == $registry->{node_id} && $_->{user}{node_id} == $member->{node_id} }
      @{ $body->{entries} || [] };
    ok( $entry, 'the entry is listed' ) or return;

    is( $entry->{data}, $data, 'its data is the screened HTML, brackets and all' );
    unlike( $entry->{comments}, qr/<script/i, 'and its comments are screened' );
    like( $entry->{comments}, qr/\[tomato\|<abbr title="a fruit">red<\/abbr>\]/, 'keeping the link for the page to make' );
    ok( !tag_inside_attribute( $entry->{data} . $entry->{comments} ), 'no tag sits inside an attribute' );
};

END {
    my $registry = $DB->getNode( 'Favorite Programming Language', 'registry' );
    my $member   = $DB->getNode( 'normaluser12', 'user' );
    $DB->{dbh}->do( q{DELETE FROM registration WHERE for_registry = ? AND from_user = ? AND data LIKE '%hover text%'},
        {}, $registry->{node_id}, $member->{node_id} ) if $registry && $member;
}

done_testing();
