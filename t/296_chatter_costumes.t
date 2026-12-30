#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 296_chatter_costumes.t
#
# During the Halloween period a member in costume is shown by their costume in
# the chatterbox and the message ticker, as in Other Users (#4673). Requests go
# through the app (app.psgi), as a signed-in member would make them.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;
use TestSeed;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $APP = $Everything::APP;
my $COSTUME = 'Spooky Ghost ' . int(rand 100000);

my $wearer = TestSeed::make_user($DB, $APP, label => 'cos-w', online => 1, password => 'pw');
my $plain  = TestSeed::make_user($DB, $APP, label => 'cos-p', online => 1, password => 'pw');
my $viewer = TestSeed::make_user($DB, $APP, label => 'cos-v', online => 1, password => 'pw');
ok($wearer && $plain && $viewer, 'made a member in costume, one without, and a viewer');

{
    my $node = $DB->getNodeById($wearer->{node_id}, 'force');
    my $vars = Everything::Settings->of($node);
    $vars->{costume} = $COSTUME;
    Everything::Settings->save($node, $vars);
}

my @made;
for my $who ($wearer, $plain) {
    $DB->sqlInsert('message', { msgtext => "hello from $who->{title}", author_user => $who->{node_id},
        for_user => 0, room => 0, -tstamp => 'NOW()' });
    push @made, $DB->{dbh}->last_insert_id(undef, undef, 'message', 'message_id');
}

sub as_viewer {
    my ($path) = @_;
    my $u = $DB->getNodeById($viewer->{node_id}, 'force');
    my $res = $test->request(HTTP::Request::Common::GET($path,
        Cookie => $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$u->{title}|$u->{passwd}")));
    return $res->content;
}

sub chatter_authors {
    my $list = eval { decode_json(as_viewer('/api/chatter/?room=0&limit=100')) } || [];
    my %by_id;
    $by_id{ $_->{author_user}{node_id} } = $_->{author_user} for @$list;
    return \%by_id;
}

sub ticker {
    my ($kind) = @_;
    return as_viewer('/title/Universal%20Message%20' . ($kind || 'XML') . '%20Ticker?for_node=0&links_noparse=1');
}

subtest 'outside the Halloween period' => sub {
    no warnings 'redefine';
    local *Everything::Dates::is_halloween = sub { 0 };

    my $authors = chatter_authors();
    ok($authors->{ $wearer->{node_id} }, 'the chatterbox has their message');
    is($authors->{ $wearer->{node_id} }{title}, $wearer->{title}, 'shown by name');
    ok(!exists $authors->{ $wearer->{node_id} }{costume}, 'no costume');

    my $xml = ticker();
    like($xml, qr{<from[^>]*>\s*\Q$wearer->{title}\E\s*</from>|node_id="$wearer->{node_id}"[^>]*>\Q$wearer->{title}\E<}, 'the ticker shows their name');
    unlike($xml, qr/\Q$COSTUME\E/, 'and not the costume');
};

subtest 'during the Halloween period' => sub {
    local $Everything::CONF->{force_halloween_mode} = 1;

    my $authors = chatter_authors();
    my $author = $authors->{ $wearer->{node_id} };
    ok($author, 'the chatterbox has their message');
    is($author->{costume}, $COSTUME, 'with their costume') if $author;
    is($author->{title}, $wearer->{title}, 'and their real name, for the link') if $author;
    ok($authors->{ $plain->{node_id} } && !exists $authors->{ $plain->{node_id} }{costume},
        'a member without a costume is shown by name');

    my $xml = ticker();
    like($xml, qr/\Q$COSTUME\E/, 'the ticker shows the costume');
    like(ticker('JSON'), qr/\Q$COSTUME\E/, '... and so does the one in JSON');
};

END {
    if ($DB) {
        $DB->sqlDelete('message', 'message_id=' . int($_)) for grep { $_ } @made;
        TestSeed::cleanup($DB);
    }
}

done_testing();
