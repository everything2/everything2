#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)

#############################################################################
# 310_registry_edit.t
#
# A registry's creator can edit its title and introduction again (#4945),
# through POST /api/registrations/:id/action/update; so can an admin.
#############################################################################

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use JSON;
use Everything;
use TestSeed;
use TestRoute;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/ || $w =~ /redefined/;
};

initEverything 'everything';
my $route = TestRoute->new($DB) or plan skip_all => "app.psgi unavailable";
my $APP   = $Everything::APP;
my $root  = $DB->getNode('root', 'user');

my $creator = TestSeed::make_user($DB, $APP, label => 'reg-c', experience => 5000, password => 'blah');
my $other   = TestSeed::make_user($DB, $APP, label => 'reg-o', experience => 5000, password => 'blah');
my $stamp   = "Registry edit $$ " . time();
my $id      = $DB->insertNode($stamp, 'registry', $creator, { doctext => 'before', input_style => 'date' }, 1);
my $taken   = $DB->insertNode("$stamp taken", 'registry', $other, { doctext => 'x' }, 1);
ok($creator && $other && $id && $taken, 'a registry, its creator and someone else');

END {
    if ($DB) {
        for my $n (map { $_ ? $DB->getNodeById($_, 'force') : () } $id, $taken) { $DB->nukeNode($n, -1, 1, 1) }
        TestSeed::cleanup($DB);
    }
}

my $update = sub { my ($who, $body, $node) = @_; return $route->post($who, '/api/registrations/' . ($node || $id) . '/action/update', $body) };
my $stored = sub { return $DB->getNodeById($id, 'force') };

is($route->page($creator, $id)->{can_edit}, 1, "the page offers its creator the edit form");
is($route->page($root, $id)->{can_edit}, 1, '... and an admin');
is($route->page($other, $id)->{can_edit}, 0, '... but nobody else');

my $r = $update->($creator, { title => "$stamp renamed", doctext => 'Caf\x{e9} birthdays' });
ok($r->{success}, 'the creator edits it') or diag explain $r;
is($stored->()->{title}, "$stamp renamed", '... the title');
is($stored->()->{doctext}, 'Caf\x{e9} birthdays', '... and the introduction');
is($stored->()->{input_style}, 'date', '... leaving the answer style alone');
is($stored->()->{author_user}, $creator->{node_id}, '... and the creator');

ok($update->($root, { doctext => 'by an admin' })->{success}, 'an admin edits just the introduction');
is($stored->()->{doctext}, 'by an admin', '... which changes');
is($stored->()->{title}, "$stamp renamed", '... and the title does not');

for my $case (
    ['someone else',              $other,   { title => 'mine now' }],
    ['a guest',                   undef,    { title => 'mine now' }],
    ['a blank title',             $creator, { title => '   ' }],
    ['a title that is taken',     $creator, { title => "$stamp taken" }],
    ['a title that is too long',  $creator, { title => 'x' x 241 }],
    ['nothing to change',         $creator, {}],
) {
    my ($name, $who, $body) = @$case;
    $r = $update->($who, $body);
    is($r->{success} ? 1 : 0, 0, "$name is refused");
    ok($r->{error}, '... with a reason');
}
$r = $update->($root, { title => 'x' }, $creator->{node_id});
is($r->{success}, 0, "something that isn't a registry is refused");
is($stored->()->{title}, "$stamp renamed", 'and after all that the title is as it was');

done_testing();
