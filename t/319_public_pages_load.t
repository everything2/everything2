#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 319_public_pages_load.t
#
# Every page that isn't staff-only (those are t/315), as a guest, a member and an
# admin, through app.psgi: the page answers, as itself, with the type React needs
# to choose its component, and with its own data rather than an error.
#
# This is the net under moving page logic out of controllers: a page that stops
# loading for one kind of reader shows up here, whatever its own tests cover.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use TestSeed;
use TestRoute;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/;
};

initEverything('development-docker');
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
END { TestSeed::cleanup($DB) if $DB }

# Members of our own: reading a page may touch the reader (their room, their unread counts)
my %who = (guest => undef, member => TestSeed::make_user($DB, $APP, label => 'pl', password => 'blah', lasttime => $DB->sqlSelect('NOW()'))->{node_id}, admin => $DB->getNode('root', 'user')->{node_id});

# Pages that turn some readers away, by name: a page that joins or leaves either list has changed
# who it's for, which should be on purpose.
my %members_only = map { $_ => 1 } split /\n/, <<'PAGES';
Admin Settings
Advanced Settings
Between the Cracks
Blind Voting Booth
chatterlight
chatterlight classic
Chatterlighter
Create a Registry
Create Category
Create Room
Decloaker
Drafts
Drafts for review
E2 Editor Beta
E2 Gift Shop
E2 Penny Jar
Edit weblog menu
Everything Document Directory
Everything Poll Creator
Everything's Obscure Writeups
go outside
Golden Trinkets
Message Inbox
Message Outbox
My Achievements
My Big Writeup List
My Recent Writeups
Node backup
Node Tracker
Nodelet Settings
Noding speedometer
Old Writeup Settings
Pit of Abomination
Random nodeshells
Recalculate XP
Recent Registry Entries
Registry Information
Sanctify user
Settings
show user vars
Silver Trinkets
Site Trajectory
Site Trajectory 2
Style Defacer
The Catwalk
The Costume Shop
The Registries
Topic Archive
Usergroup discussions
usergroup message archive
Usergroup Picks
Voting Oracle
Wheel of Surprise
Your filled nodeshells
Your Gravatar
Your ignore list
Your Nodeshells
PAGES
my %staff_only = map { $_ => 1 } split /\n/, <<'PAGES';
E2 Collaboration Nodes
Manna from heaven
Your insured writeups
PAGES

# (fullpage is otherwise the XML and JSON tickers, which have no React page and tests of their own)
my %seen;
for my $type (qw(superdoc superdocnolinks fullpage)) {
    my $csr = $DB->sqlSelectMany('node_id, title', 'node', 'type_nodetype=' . $DB->getType($type)->{node_id}, 'ORDER BY title');
    my @pages;
    while (my $row = $csr->fetchrow_hashref) { push @pages, $row if $type ne 'fullpage' || $row->{title} =~ /\Achatterlight/i }
    ok(scalar(@pages), "there are $type pages to check");

    for my $page (@pages) {
        $seen{ $page->{title} } = 1;
        my @wrong;
        for my $role (qw(guest member admin)) {
            my $closed = ($role eq 'guest' && $members_only{ $page->{title} }) || ($role ne 'admin' && $staff_only{ $page->{title} });
            my $r = $route->get($who{$role}, "/api/pagestate?node_id=$page->{node_id}");
            my $given = $r->{node} && $r->{node}{node_id} == $page->{node_id};
            my $problem = $route->status != 200              ? 'status ' . $route->status
                        : $closed                            ? ($given ? 'is let in' : undef)
                        : !$given                            ? 'gets ' . ($r->{node} ? $r->{node}{title} : $r->{error} // 'nothing')
                        : !$r->{contentData}{type}           ? 'no type for React'
                        :                                      undef;
            push @wrong, "$role: $problem" if $problem;
        }
        is(join('; ', @wrong), '', "$type: $page->{title}");
    }
}
is(join(', ', sort grep { !$seen{$_} } keys %members_only, keys %staff_only), '', 'every page named above still exists');

done_testing();
