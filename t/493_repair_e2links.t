#!/usr/bin/perl -w
# Links saved in the editor's own form become E2 links (tools/jobs/repair_e2links.pl). The same cases
# are run through the editor's code by EditorRoundTrip.test.js.

use strict;
use warnings;
use utf8;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use JSON;
use Everything;
use TestSeed;

my $ROOT = "$FindBin::Bin/..";
my $JOB  = "$ROOT/tools/jobs/repair_e2links.pl";

initEverything 'everything';
require $JOB;

my $cases = do { open my $fh, '<', "$ROOT/tests/fixtures/e2links.json" or die $!; local $/; decode_json(<$fh>) };
is((main::to_e2_links($_->[1]))[0], $_->[2], $_->[0]) for @$cases;

my $dbh    = $DB->getDatabaseHandle();
my $author = TestSeed::make_user($DB, $APP, label => 'e2l', password => 'blah');
END { TestSeed::cleanup($DB) if $DB }

my %id;
sub draft {
    my ($name, $text) = @_;
    $id{$name} = $DB->insertNode("e2link $name $$", 'draft', $author, { doctext => $text });
    $dbh->do("UPDATE document SET edittime = '2020-01-02 03:04:05' WHERE document_id = ?", undef, $id{$name});
    return;
}
sub text { my ($name) = @_; return $dbh->selectrow_array('SELECT doctext FROM document WHERE document_id = ?', undef, $id{$name}) }
END { if ($DB) { $DB->nukeNode($DB->getNodeById($_), -1, 1) for values %id } }

draft(broken => '<p>café <e2link title="Foo"><em>föö</em></e2link> ★</p>');
draft(fine   => '<p>[Foo] and Foo</p>');
draft(odd    => '<p>about &lt;e2link and <e2link bogus');

sub job {
    my (%env) = @_;
    local %ENV = (%ENV, E2_AFTER => $id{broken} - 1, %env);
    delete local $ENV{PERL5LIB};
    my $said = qx{perl $JOB 2>&1};
    return $said;
}

my $said = job();
like($said, qr/draft $id{broken}: 1 link\(s\)$/m, 'a dry run lists it');
like($said, qr/draft $id{odd}: 0 link\(s\), left alone/, '  and what it can\'t read');
unlike($said, qr/$id{fine}|Foo/, '  and nothing else, nor the texts');
like(text('broken'), qr/<e2link/, '  and changes nothing');

my $version = $DB->sqlSelect('version', 'version', "version_id=$id{broken}") || 0;
like(job(E2_APPLY => 1), qr/1 repaired, 1 left alone/, 'applied');
is(text('broken'), '<p>café [Foo|<em>föö</em>] ★</p>', 'the link is one, and the rest is as it was');
is(text('fine'), '<p>[Foo] and Foo</p>', 'other texts too');
is($dbh->selectrow_array('SELECT edittime FROM document WHERE document_id = ?', undef, $id{broken}), '2020-01-02 03:04:05', 'it isn\'t an edit');
cmp_ok($DB->sqlSelect('version', 'version', "version_id=$id{broken}"), '>', $version, 'the site reads it again');
like(job(E2_APPLY => 1), qr/1 text\(s\) with 0 link\(s\): 0 repaired/, 'and a second run finds nothing to repair');

done_testing();
