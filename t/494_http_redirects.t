#!/usr/bin/perl
#############################################################################
# The load balancer's redirects say which port to go to (#5052). Without one
# it keeps the port the request came in on, and an http:// address goes to
# https://...:80, where nothing answers https.
#############################################################################
use strict;
use warnings;

use FindBin;
use JSON;
use Test::More;

open my $fh, '<:raw', "$FindBin::Bin/../cf/everything2-production.json" or plan skip_all => 'no template here';
my $template = decode_json(do { local $/ = undef; <$fh> });
close $fh;

my %redirects;
my $find;
$find = sub {
    my ($of, $value) = @_;
    if (ref $value eq 'HASH') {
        push @{ $redirects{$of} }, $value->{RedirectConfig} if $value->{RedirectConfig};
        $find->($of, $_) foreach values %$value;
    }
    elsif (ref $value eq 'ARRAY') { $find->($of, $_) foreach @$value; }
    return;
};
$find->($_, $template->{Resources}{$_}) foreach keys %{ $template->{Resources} };

ok($redirects{ELBContainerizedAppHTTPListener}, 'http:// is redirected');
foreach my $of (sort keys %redirects) {
    is_deeply([ map { [ @$_{qw(Protocol Port)} ] } @{ $redirects{$of} } ], [ map { [ 'HTTPS', '443' ] } @{ $redirects{$of} } ],
        "$of goes to https on its own port");
}

done_testing();
