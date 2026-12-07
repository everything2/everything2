#!/usr/bin/perl
# JSON embedded in the page's <script> elements (the e2 page data and the JSON-LD block) carries
# no raw markup characters: <, > and & are \u-escaped, as are U+2028/U+2029. JSON allows these
# escapes, so the data decodes to the same values.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use Everything;
use Everything::HTMLShell;

initEverything 'everything';

subtest 'script_safe_json escapes markup characters and decodes the same' => sub {
    ok( Everything::HTMLShell->can('script_safe_json'), 'HTMLShell has script_safe_json' ) or return;
    my $data = { text => "<p>a & b</p> \x{2028}\x{2029} <!-- x -->", n => 1 };
    my $json = Everything::HTMLShell::script_safe_json( JSON->new->canonical->encode($data) );
    unlike( $json, qr/[<>&\x{2028}\x{2029}]/, 'no raw markup characters or line separators' );
    is_deeply( JSON->new->decode($json), $data, 'decodes to the same data' );
};

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

# A published writeup whose text has markup, viewed as a guest
my ($writeup_id) = $DB->{dbh}->selectrow_array(
    q{SELECT n.node_id FROM node n JOIN document d ON d.document_id = n.node_id
       WHERE n.type_nodetype = ? AND d.doctext LIKE '%<%' ORDER BY n.node_id LIMIT 1},
    {}, $DB->getType('writeup')->{node_id} );
plan skip_all => 'no writeup with markup in dev' unless $writeup_id;

sub strings_with_markup {
    my ($v) = @_;
    return grep { /</ } ( ref $v eq 'HASH' ? map { strings_with_markup($_) } values %$v
                        : ref $v eq 'ARRAY' ? map { strings_with_markup($_) } @$v
                        : defined $v && !ref $v ? $v : () );
}

for my $path ( '/', "/node/$writeup_id" ) {
    subtest "page $path" => sub {
        my $html = $test->request( HTTP::Request::Common::GET($path) )->content;

        my ($e2) = $html =~ m{<script id="nodeinfojson"[^>]*>e2 = (.*?)</script>}s;
        ok( defined $e2, 'has the page data' ) or return;
        unlike( $e2, qr/[<>]/, 'page data has no raw < or >' );
        my $data = eval { JSON->new->decode($e2) };
        ok( $data, 'page data is valid JSON' ) or diag $@;
        ok( scalar( strings_with_markup($data) ), 'and still carries markup in its values' )
          if $path ne '/';

        my ($ld) = $html =~ m{<script type="application/ld\+json">(.*?)</script>}s;
        ok( defined $ld, 'has the JSON-LD block' ) or return;
        unlike( $ld, qr/[<>]/, 'JSON-LD has no raw < or >' );
        ok( eval { JSON->new->utf8->decode($ld) }, 'JSON-LD is valid JSON' ) or diag $@;
    };
}

done_testing();
