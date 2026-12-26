#!/usr/bin/perl -w

use strict;
use warnings;

# The user information XML page: one root element on every answer, and the member it was asked for

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use XML::Parser;
use Everything;
use TestRoute;

initEverything 'everything';

my $DB    = $Everything::DB;
my $route = TestRoute->new($DB) or plan skip_all => 'app.psgi unavailable';
my $page  = $DB->sqlSelect('node_id', 'node', q{title='user information xml'});
my $root  = $DB->getNode('root', 'user');

my $ask = sub {
    my ($args) = @_;
    $route->get(undef, "/?node_id=$page&$args");
    # Each element's attributes and text, by name
    my (%seen, @open);
    my $parser = XML::Parser->new(Handlers => {
        Start => sub { my (undef, $name, %attr) = @_; push @open, $name; $seen{$name} = { %attr, text => '' }; },
        Char  => sub { $seen{ $open[-1] }{text} .= $_[1]; },
        End   => sub { pop @open; },
    });
    ok(eval { $parser->parse($route->content); 1 }, "well-formed: $args") or diag $@, $route->content;
    ok($seen{userinformation}, '...with its root element');
    return \%seen;
};

my $user = $ask->('finger_title=root');
is($user->{title}{text}, 'root', 'the member asked for');
is($user->{node_id}{text}, $root->{node_id}, '...and their id');
is($user->{info}{node_id}, $page, 'the page says which page it is');
ok($user->{group}, 'their groups are elements');
is($ask->("finger_id=$root->{node_id}")->{title}{text}, 'root', 'asked for by id');
ok($ask->($_)->{error}, 'an error is an element') for 'finger_id=abc', 'finger_id=999999999', 'finger_title=nobody-by-this-name', 'help=1';

done_testing();
