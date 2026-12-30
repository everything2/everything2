#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 307_new_poll_notification.t
#
# Making a poll current (POST /api/polls/set_current) tells the members who
# follow "a new e2poll is posted": their /api/notifications lists "New poll:"
# with a link to it (#4936). Members who don't follow it see nothing.
#
# Serial in t/run.pl: making a poll current closes the site's current poll.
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

my $APP   = $Everything::APP;
my $root  = $DB->getNode('root', 'user');
my $notif = $DB->getNode('e2poll', 'notification');
ok($notif, 'the e2poll notification exists');

my $follower = TestSeed::make_user($DB, $APP, label => 'np-f', password => 'blah');
Everything::Settings->save($follower, { %{ Everything::Settings->of($follower) || {} },
    settings => encode_json({ notifications => { $notif->{node_id} => 1 } }) });
my $other = TestSeed::make_user($DB, $APP, label => 'np-o', password => 'blah');
ok($follower && $other, 'a member who follows new polls, and one who doesn\'t');

my @was_current = map { $_->{node_id} } $DB->getNodeWhere({ poll_status => 'current' }, 'e2poll');
my $title = "New poll notification $$ " . time();
my $poll = $DB->insertNode($title, 'e2poll', $root, {
    poll_author => $root->{node_id}, question => 'Tea or coffee?', doctext => "Tea\n\nCoffee",
    poll_status => 'new', totalvotes => 0, e2poll_results => '0,0',
}, 'skip maintenance');

END {
    if ($DB) {
        if ($poll) {
            $DB->sqlDelete('notified', "notification_id=$notif->{node_id} AND args LIKE '%$poll%'") if $notif;
            if (my $n = $DB->getNodeById($poll, 'force')) { $DB->nukeNode($n, -1, 1) }
            $DB->sqlDelete('tomb', "node_id=$poll");
        }
        # Put back whichever poll was current before the test
        for my $id (@was_current) {
            my $p = $DB->getNodeById($id, 'force') or next;
            $p->{poll_status} = 'current';
            $DB->updateNode($p, -1);
        }
        TestSeed::cleanup($DB);
    }
}

sub cookie_for {
    my ($u) = @_;
    my $n = $DB->getNodeById($u->{node_id}, 'force');
    return $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$n->{title}|$n->{passwd}");
}

# The notification texts a member's notifications list shows that mention the poll
sub poll_notices {
    my ($u) = @_;
    my $res = $test->request(HTTP::Request::Common::GET('/api/notifications/', Cookie => cookie_for($u)));
    my $list = eval { decode_json($res->content)->{notifications} } || [];
    return [ grep { $_->{text} =~ /\Q$title\E/ } @$list ];
}

is(scalar @{ poll_notices($follower) }, 0, 'before: the follower has no notice of the poll');

my $set = $test->request(HTTP::Request::Common::POST('/api/polls/set_current', Cookie => cookie_for($root),
    'Content-Type' => 'application/json', Content => encode_json({ poll_id => $poll })));
is(eval { decode_json($set->content)->{success} }, 1, 'an admin makes the poll current');

my $seen = poll_notices($follower);
is(scalar @$seen, 1, 'the follower now has one notice of it');
is($seen->[0]{text}, "New poll: [$title\[e2poll]]", '... saying there is a new poll, linked by type');

is(scalar @{ poll_notices($other) }, 0, 'a member who doesn\'t follow new polls sees nothing');

done_testing();
