#!/usr/bin/perl
# A usergroup can have another usergroup as a member, as Content Editors does. Its page lists the
# inner group along with the users, and so does the member list returned after an edit.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $root = $DB->getNode('root', 'user');
my %member = map { $_ => $DB->getNode($_, 'user') } qw(genericdev genericeditor);
my $inner = $DB->getNode('edev', 'usergroup');
plan skip_all => 'missing dev fixtures' unless $root && $inner && $member{genericdev} && $member{genericeditor};

my @cookie = (Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$root->{title}|$root->{passwd}"));

my $id = $DB->insertNode("Nested group $$" . time, 'usergroup', $root, {}, 1);
ok($id, 'there is a usergroup');
$DB->insertIntoNodegroup($DB->getNodeById($id), $root, [$inner->{node_id}, $member{genericdev}{node_id}]);

sub flags_of { my ($group) = @_; return { map { $_->{title} => $_->{flags} } @$group } }

foreach my $viewer ([guest => ()], [root => @cookie]) {
  my ($who, @as) = @$viewer;
  my $page = $test->request(HTTP::Request::Common::GET("/node/$id", @as));
  is($page->code, 200, "$who can open its page");
  my ($json) = $page->content =~ /"group"\s*:\s*(\[.*?\])/s;
  is_deeply(flags_of($json ? JSON->new->utf8->decode($json) : []), { edev => '', genericdev => '' },
    '... which lists the group and the user in it');
}

my $added = $test->request(HTTP::Request::Common::POST("/api/usergroups/$id/action/adduser", @cookie,
  'Content-Type' => 'application/json', Content => encode_json([$member{genericeditor}{node_id}])));
is($added->code, 200, 'adding a member works');
is_deeply(flags_of((eval { decode_json($added->content) } || {})->{group} || []),
  { edev => '', genericdev => '', genericeditor => '$' }, '... and returns everyone in the group, with the editor marked');

my $editors = $DB->getNode('Content Editors', 'usergroup');
is($test->request(HTTP::Request::Common::GET("/node/$editors->{node_id}"))->code, 200, 'the Content Editors page opens');

$DB->nukeNode($DB->getNodeById($id), -1, 1);
done_testing;
