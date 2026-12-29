#!/usr/bin/perl -w

# Coverage for the Atom + Podcast feeds. These are the surviving XML feed
# surfaces (real subscribers per ALB logs). #4300, #5089
#   *_atom_feed and a discussion's own feed -> Everything::AtomFeed

use strict;
use warnings;

## no critic (RegularExpressions RequireExtendedFormatting RequireLineBoundaryMatching RequireDotMatchAnything)
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::Page::new_writeups_atom_feed;
use Everything::Page::cool_archive_atom_feed;
use Everything::Page::podcast_rss_feed;
use Everything::AtomFeed;
use MockRequest;
use TestSeed;
use XML::Parser;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/;
};

initEverything('development-docker');
my $DB   = $Everything::DB;
my $APP  = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB; }
my $root = $DB->getNode('root', 'user');

sub feed_req {
    my (%qp) = @_;
    my $request = MockRequest->new(query_params => { %qp });
    $request->{user} = $APP->node_by_id($root->{node_id});
    return $request;
}

# --- New Writeups Atom Feed: main path ---
{
    my $page = Everything::Page::new_writeups_atom_feed->new();
    my $r = eval { $page->display(feed_req()) };
    ok($r, 'new_writeups_atom_feed display did not die') or diag($@);
    is($r->[0], $page->HTTP_OK, 'new_writeups: HTTP_OK');
    is($r->[2]{type}, 'application/atom+xml', 'new_writeups: atom mimetype');
    like($r->[1], qr/<feed/, 'new_writeups: has <feed> root');
}

# --- foruser path ---
{
    my $page = Everything::Page::new_writeups_atom_feed->new();
    my $r = eval { $page->display(feed_req(foruser => 'root')) };
    ok($r, 'new_writeups foruser feed did not die') or diag($@);
    is($r->[0], $page->HTTP_OK, 'new_writeups foruser: HTTP_OK');
    is($r->[2]{type}, 'application/atom+xml', 'new_writeups foruser: atom mimetype');
}

# --- Cool Archive Atom Feed: default path ---
{
    my $page = Everything::Page::cool_archive_atom_feed->new();
    my $r = eval { $page->display(feed_req()) };
    ok($r, 'cool_archive_atom_feed display did not die') or diag($@);
    is($r->[0], $page->HTTP_OK, 'cool_archive: HTTP_OK');
    is($r->[2]{type}, 'application/atom+xml', 'cool_archive: atom mimetype');
    like($r->[1], qr/<feed/, 'cool_archive: has <feed> root');
}

# --- Podcast RSS Feed ---
{
    my $page = Everything::Page::podcast_rss_feed->new();
    my $r = eval { $page->display(feed_req()) };
    ok($r, 'podcast_rss_feed display did not die') or diag($@);
    is($r->[0], $page->HTTP_OK, 'podcast: HTTP_OK');
    is($r->[2]{type}, 'application/rss+xml', 'podcast: rss mimetype');
    like($r->[1], qr/<rss/, 'podcast: has <rss> root');
    # <item> children must be real XML elements, not HTML-escaped text. The old
    # code concatenated $XG->title(...) . $XG->link(...) with '.', stringifying
    # them before $XG->item() so item() escaped the whole thing to &lt;title&gt;.
    unlike($r->[1], qr/&lt;title&gt;/, 'podcast item children are real XML, not escaped');

    # Each episode carries the date it was published, in UTC
    my $id = 990_000_889;
    my $clear = sub { $DB->sqlDelete('podcast', "podcast_id=$id"); $DB->sqlDelete('node', "node_id=$id"); };
    $clear->();
    $DB->sqlInsert('node', { node_id => $id, title => 'Test episode', type_nodetype => $DB->getType('podcast')->{node_id}, author_user => 113 });
    $DB->sqlInsert('podcast', { podcast_id => $id, link => 'https://example.com/e.mp3', description => 'x', pubdate => '2013-10-29 14:05:06' });
    my $body = eval { $page->display(feed_req())->[1] } // '';
    $clear->();
    like($body, qr{<guid>https://example.com/e.mp3</guid>.*?<pubDate>Tue, 29 Oct 2013 14:05:06 \+0000</pubDate>}s, "podcast: the episode's own date");
}

# --- Every feed is well-formed XML, whatever the request or stored names hold ---
# Parse the whole document (XML::Parser dies on anything malformed) and return a
# lookup of the text inside each named element, so callers can check that values
# come back as the same text rather than as markup.
sub parse_feed {
    my ($xml, $name) = @_;
    my %text;
    my @open;
    my $ok = eval {
        XML::Parser->new(Handlers => {
            Start => sub { push @open, [ $_[1], '' ] },
            Char  => sub { $open[-1][1] .= $_[1] if @open },
            End   => sub { my $e = pop @open; push @{ $text{ $e->[0] } }, $e->[1] },
        })->parse($xml);
        1;
    };
    ok($ok, "$name parses as XML") or diag("$@\n$xml");
    return \%text;
}

{
    my $odd = q{Q&A <i>"quoted"</i> 'feeds' & <more>};

    # A name that matches no user, echoed back in the Cool Archive feed
    my $page = Everything::Page::cool_archive_atom_feed->new();
    my $r = $page->display(feed_req(cooluser => $odd, useraction => 'cooled'));
    my $t = parse_feed($r->[1], 'cool archive feed for an unknown user');
    unlike($r->[1], qr/<i>/, 'the unknown name is not echoed as markup');

    # An author whose stored name has markup characters, with one writeup
    my $author = TestSeed::make_user($DB, $APP, label => 'feedname', title => "$odd $$");
    my $ts     = time();
    my $e2node_id = $DB->insertNode("Feed Target $ts", 'e2node', $root, { title => "Feed Target $ts" });
    my $wu_id     = $DB->insertNode("Feed Target $ts (idea)", 'writeup', $author, {
        parent_e2node      => $e2node_id,
        doctext            => 'A plain entry.',
        wrtype_writeuptype => $DB->getNode('idea', 'writeuptype')->{node_id},
    });
    $DB->sqlUpdate('writeup', { publishtime => '2021-05-05 12:00:00' }, "writeup_id=$wu_id");

    my $user_page = Everything::Page::new_writeups_atom_feed->new();
    my $ur = $user_page->display(feed_req(foruser => $author->{title}));
    my $ut = parse_feed($ur->[1], "an author's own feed");
    is($ut->{title}[0], "$author->{title}'s New Writeups", 'feed title holds the name as text');
    is($ut->{name}[0], $author->{title}, 'entry author holds the name as text');

    local $ENV{HTTP_HOST} = 'everything2.com"';
    my $feed_of = sub { return Everything::AtomFeed->xml(title => $odd, id => 'x', page => 'x', self => 'x', entries => [ grep { $_ } map { $APP->node_by_id($_) } @_ ]) };
    parse_feed($feed_of->($wu_id), 'a feed built under an odd Host header');

    my $note = parse_feed(Everything::AtomFeed->xml(title => 'T', id => 'x', page => 'x', self => 'x', note => $odd), 'a feed with something to say');
    is($note->{subtitle}[0], $odd, 'which it says as text');

    # A feed is text: the response encodes it, once (#5089)
    {
        my $quote = "that\x{2019}s a caf\x{e9}";
        my $wu = $DB->getNodeById($wu_id, 'force');
        $wu->{doctext} = "$quote and more";
        $DB->updateNode($wu, -1);
        $DB->sqlInsert('coolwriteups', { coolwriteups_id => $wu_id, cooledby_user => $root->{node_id}, -tstamp => 'NOW()' });
        $DB->sqlUpdate('writeup', { cooled => 1 }, "writeup_id=$wu_id");
        my %feeds = (
            'the Cool Archive' => $page->display(feed_req(cooluser => $author->{title}, useraction => 'written')),
            'an author'        => $user_page->display(feed_req(foruser => $author->{title})),
        );
        like($feeds{$_}[1], qr/\Q$quote\E/, "$_: the text as it was written") for sort keys %feeds;
        $DB->sqlDelete('coolwriteups', "coolwriteups_id=$wu_id");
    }

    # The New Writeups list is cached, so it can name writeups that have since been deleted or
    # are no longer writeups (#4848): the feed leaves those out and keeps the rest.
    {
        my $gone = $DB->insertNode("Feed Gone $ts", 'document', $root, {}, 1);
        $DB->nukeNode($DB->getNodeById($gone, 'force'), -1, 1, 1);
        for my $case ([ 'first', $gone, $wu_id ], [ 'last', $wu_id, $gone ], [ 'alone', $gone ]) {
            my ($where, @ids) = @$case;
            my $want = grep { $_ == $wu_id } @ids;
            my $n = () = $feed_of->(@ids) =~ /<entry>/g;
            is($n, $want, "a deleted node listed $where adds no entry and hides none");
        }

        no warnings 'redefine';
        local *Everything::Node::user::new_writeups =
            sub { return [ map { { node_id => $_ } } $gone, $e2node_id, $wu_id ] };
        my $r = Everything::Page::new_writeups_atom_feed->new->display(feed_req());
        my $t = parse_feed($r->[1], 'a feed whose list is out of date');
        is_deeply($t->{name}, [ $author->{title} ], 'it has the one writeup still there');
    }

    $DB->nukeNode($DB->getNodeById($wu_id, 'force'), -1, 1)     if $DB->getNodeById($wu_id, 'force');
    $DB->nukeNode($DB->getNodeById($e2node_id, 'force'), -1, 1) if $DB->getNodeById($e2node_id, 'force');
}

done_testing();
