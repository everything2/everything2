#!/usr/bin/perl
# What search engines are told: one address per page (canonical, sitemap and links agree), old
# twice-encoded addresses redirect to it, the sitemap lists writers rather than every account, and
# titles, dates and descriptions say what the page is.
use strict;
use warnings;
use utf8;
use FindBin;
use lib "$FindBin::Bin/lib";
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use HTML::Entities qw(decode_entities);
use Everything;
use Everything::Constants;
use TestSeed;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $site  = 'https://' . $Everything::CONF->canonical_web_server;
my $root  = $DB->getNode( 'root', 'user' );
my $thing = $DB->getNode( 'thing', 'writeuptype' );
my $stamp = $$ . time;
my @nodes;

my $writer = TestSeed::make_user( $DB, $APP, label => 'seo-writer' );
my $reader = TestSeed::make_user( $DB, $APP, label => 'seo-reader' );

sub add_writeup {
    my ( $title, %more ) = @_;
    my $e2node  = $DB->insertNode( $title, 'e2node', $root, {}, 1 );
    my $writeup = $DB->insertNode( "$title (thing)", 'writeup', $writer,
        { doctext => "<p>About $stamp</p>", parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id}, publishtime => '2020-02-03 04:05:06', %more }, 1 );
    $DB->insertIntoNodegroup( $DB->getNodeById( $e2node, 'force' ), $root, $writeup );
    push @nodes, $writeup, $e2node;
    return ( $e2node, $writeup );
}

END {
    if ($DB) {
        for my $id (@nodes) {
            my $n = $DB->getNodeById( $id, 'force' );
            $DB->nukeNode( $n, -1, 1, 1 ) if $n;
        }
        TestSeed::cleanup($DB);
    }
}

sub get { return $test->request( HTTP::Request::Common::GET(shift) ) }

sub head_of {
    my $html = get(shift)->decoded_content;
    my %h;
    ( $h{title} )     = $html =~ m{<title>([^<]*)</title>};
    ( $h{canonical} ) = $html =~ /<link rel="canonical" href="([^"]*)"/;
    ( $h{robots} )    = $html =~ /<meta name="robots" content="([^"]*)"/;
    $h{$1} = $2 while $html =~ /<meta (?:property|name)="((?:og|twitter|article):[^"]+|description)" content="([^"]*)"/g;
    my ($ld) = $html =~ m{<script type="application/ld\+json">(.*?)</script>}s;
    $h{ld} = { map { $_->{'@type'} => $_ } @{ JSON->new->utf8(0)->decode( $ld // '{"@graph":[]}' )->{'@graph'} } };
    $_ = decode_entities($_) for grep { defined && !ref } values %h;
    return \%h;
}

my ( $e2node, $writeup ) = add_writeup("Who's asking? & why, $stamp");
my $enc = "Who%27s+asking%3F+%26+why%2C+$stamp";
( my $user_enc = $writer->{title} ) =~ s/ /+/g;

subtest 'one address per page' => sub {
    is( head_of("/node/$e2node")->{canonical}, "$site/title/$enc", 'an e2node' );
    is( head_of("/node/$writeup")->{canonical}, "$site/user/$user_enc/writeups/$enc", 'a writeup' );
    is( head_of("/node/$writer->{node_id}")->{canonical}, "$site/user/$user_enc", 'a user' );
    is( head_of('/title/Cool%20Archive')->{canonical}, "$site/node/superdoc/Cool+Archive", 'a page' );
    is( head_of('/')->{canonical}, "$site/", 'the home page is the site address' );
    is( head_of('/')->{'og:url'}, "$site/", '  in link previews too' );
    is( head_of('/')->{ld}{WebPage}{url}, "$site/", '  and in the structured data' );
};

subtest 'the sitemap has the same addresses' => sub {
    my $xml = $APP->sitemap_batch_xml( [ $Everything::CONF->default_guest_node, $e2node, $writeup, $writer->{node_id} ] );
    my @locs = map { decode_entities($_) } $xml =~ m{<loc>([^<]*)</loc>}g;
    is( scalar @locs, 4, 'all four are listed' );
    my $sitemap_site = $Everything::CONF->site_url;
    my @canonical = map { ( my $c = head_of($_)->{canonical} ) =~ s/^\Q$site\E/$sitemap_site/; $c } '/', "/node/$e2node", "/node/$writeup", "/node/$writer->{node_id}";
    is_deeply( \@locs, \@canonical, 'and each is its page\'s canonical address' );
    my ($user_mod) = $xml =~ m{/user/\Q$user_enc\E</loc>\s*<lastmod>([^<]*)}s;
    is( $user_mod, '2020-02-03', 'a profile changed when its owner last published, not when they signed in' );

    my @batches = @{ $APP->sitemap_batches };
    my %listed  = map { $_ => 1 } map { @$_ } @batches;
    ok( $listed{ $writer->{node_id} },  'someone who has written is in the sitemap' );
    ok( !$listed{ $reader->{node_id} }, 'someone who has not is left out' );
    is( $batches[0][0], $Everything::CONF->default_guest_node, 'the home page comes first' );
    is( scalar( grep { @$_ > 50_000 } @batches ), 0, 'no file is over the limit of 50,000 addresses' );
};

subtest 'addresses encoded twice redirect' => sub {
    my %moved = (
        "/title/Who%2527s+asking%253F+%2526+why%252C+$stamp" => "/title/$enc",
        "/title/Who%2527s+asking%253F+%2526+why%252C+$stamp?showwidget=showCs1" => "/title/$enc",
        "/node/e2node/Who%2527s%2520asking%253F%2520%2526%2520why%252C%2520$stamp" => "/title/$enc",
        "/user/$user_enc/writeups/Who%2527s+asking%253F+%2526+why%252C+$stamp" => "/user/$user_enc/writeups/$enc",
        "/user/root/writeups/Who%2527s+asking%253F+%2526+why%252C+$stamp" => "/title/$enc",
    );
    for my $from ( sort keys %moved ) {
        my $res = get($from);
        is( $res->code, 301, "$from moves permanently" );
        is( $res->header('Location'), $moved{$from}, '  to the page\'s own address' );
    }
    is( get("/title/$enc")->code, 200, 'the normal address opens' );
    is( get("/title/Nothing%253F+$stamp")->code, 200, 'one that finds nothing either way' );
    is( head_of("/title/Nothing%253F+$stamp")->{robots}, 'noindex,follow', '  still says so' );

    my ($percent) = add_writeup("Sure %3F $stamp");
    is( get("/title/Sure+%253F+$stamp")->code, 200, 'a title that really has %3F in it opens' );
    is( head_of("/title/Sure+%253F+$stamp")->{canonical}, "$site/title/Sure+%253F+$stamp", '  as itself' );

    my $draft = $DB->insertNode( "Unseen? $stamp", 'draft', $writer, { doctext => 'x' }, 1 );
    push @nodes, $draft;
    is( get("/title/Unseen%253F+$stamp")->code, 200, 'a draft is not given away' );
};

subtest 'titles' => sub {
    my $title = "Who's asking? & why, $stamp";
    is( head_of('/')->{title}, 'Everything2: A writing website about everything', 'home' );
    is( head_of("/node/$e2node")->{title}, "$title - Everything2", 'an e2node' );
    my $w = head_of("/node/$writeup");
    is( $w->{title}, "$title by $writer->{title} - Everything2", 'a writeup names its author' );
    is( $w->{$_}, $w->{title}, "  $_ is the same" ) for qw(og:title twitter:title);
    is( $w->{ld}{Article}{headline}, "$title (thing)", '  the structured-data headline stays plain' );
    is( head_of("/node/$writer->{node_id}")->{title}, "$writer->{title} - Everything2", 'a user' );
    is( head_of('/title/Cool%20Archive')->{title}, 'Cool Archive - Everything2', 'a page' );
    is( head_of("/title/Nothing+here+$stamp")->{title}, 'Findings - Everything2', 'no stray colon after Findings' );
};

subtest 'dates' => sub {
    my $w = head_of("/node/$writeup");
    is( $w->{'article:published_time'}, '2020-02-03T04:05:06Z', 'published, with its timezone' );
    is( $w->{ld}{Article}{datePublished}, '2020-02-03T04:05:06Z', 'and the same in the structured data' );
    like( $w->{ld}{Article}{dateModified} // '', qr/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/, 'modified' );
    is( $APP->iso_date_if_known($_), undef, ( $_ // 'undef' ) . ' is not a date' )
        for undef, '', '0000-00-00 00:00:00', Everything::Constants->ZERO_DATE_SENTINEL;
};

subtest 'profiles' => sub {
    is( head_of("/node/$writer->{node_id}")->{robots}, 'index,follow', 'a writer\'s profile can be listed' );
    is( head_of("/node/$reader->{node_id}")->{robots}, 'noindex,follow', 'an empty one is not' );
    my $state = decode_json( get("/api/pagestate?node_id=$reader->{node_id}")->content );
    is( $state->{meta}{robots}, 'noindex,follow', '  /api/pagestate agrees' );
    is( $state->{meta}{title}, "$reader->{title} - Everything2", '  and has the same title' );

    $DB->sqlUpdate( 'document', { doctext => '<p>I write about [cheese|fine cheese].</p>' }, "document_id=$writer->{node_id}" );
    my $user = $DB->getNodeById( $writer->{node_id}, 'force' );
    $user->{createtime} = '2001-05-06 07:08:09';
    my $n = $APP->node_by_id( $writer->{node_id} );
    $n->NODEDATA->{createtime} = '2001-05-06 07:08:09';
    $n->NODEDATA->{doctext}    = '<p>I write about [cheese|fine cheese].</p>';
    is( $n->metadescription, "$writer->{title} has been a member of Everything2 since 2001, with 2 writeups. I write about fine cheese.",
        'a profile describes its owner' );
};

subtest 'descriptions and the share image' => sub {
    my $cool = head_of('/title/Cool%20Archive');
    like( $cool->{description}, qr/marked "cool"/, 'a main page has its own description' );
    is( $cool->{'og:description'}, $cool->{description}, '  link previews use it' );
    like( head_of('/')->{description}, qr/^Everything2 is a community/, 'the home page has the site\'s' );
    require Everything::PageDescriptions;
    for my $title ( 'Cool Archive', 'Sign up', "Everything's Best Users", 'historical iron noder stats' ) {
        cmp_ok( length( Everything::PageDescriptions::for_title($title) // '' ), '<=', 160, "$title fits a search result" );
        ok( $DB->getNode( $title, 'superdoc' ), '  and is a real page' );
    }
    is( $cool->{'og:image'}, "$site/static/share-image.png", 'pages have a picture for link previews' );
    is( $cool->{'twitter:image'}, $cool->{'og:image'}, '  in both forms' );
    ok( -s "/var/everything/www/static/$_", "$_ exists" ) for qw(share-image.png icon-192.png apple-touch-icon.png);
};

subtest 'e2nodes with no writeups' => sub {
    is( head_of("/node/$e2node")->{robots}, 'index,follow', 'an e2node with a writeup can be listed' );
    my $title = "Nobody has written this $stamp";
    my $empty = $DB->insertNode( $title, 'e2node', $root, {}, 1 );
    push @nodes, $empty;
    ( my $path = "/title/$title" ) =~ s/ /+/g;
    is( head_of($path)->{robots}, 'noindex,follow', 'an empty one is not, though its links are followed' );
    is( decode_json( get("/api/pagestate?node_id=$empty")->content )->{meta}{robots}, 'noindex,follow', '  /api/pagestate agrees' );

    my $first = $DB->insertNode( "$title (thing)", 'writeup', $writer,
        { doctext => '<p>Now somebody has.</p>', parent_e2node => $empty, wrtype_writeuptype => $thing->{node_id}, publishtime => '2020-02-03 04:05:06' }, 1 );
    unshift @nodes, $first;
    $DB->insertIntoNodegroup( $DB->getNodeById( $empty, 'force' ), $root, $first );
    is( head_of($path)->{robots}, 'index,follow', 'and its first writeup lists it again' );

    # Below the reputation guests see: the page says a writeup is hidden, so it isn't an empty e2node
    $DB->sqlUpdate( 'node', { reputation => -50 }, "node_id=$first" );
    $DB->getCache->incrementGlobalVersion( $DB->getNodeById($first) );
    is( head_of($path)->{robots}, 'index,follow', '  even if guests are not shown that writeup' );
};

done_testing();
