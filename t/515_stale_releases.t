#!/usr/bin/perl
# Which releases' scripts a build deletes from the assets bucket (#5111): those from more than 30
# days ago, but never the latest few.
use strict;
use warnings;
use FindBin;
use Test::More;

my $tools = "$FindBin::Bin/../tools";
plan skip_all => 'no ruby here' if system('ruby -v >/dev/null 2>&1');

sub deleted {
    my ($uploads, $keep) = @_;    # { prefix => days ago, or undef if there is nothing in it }
    my $hash = join ', ', map { "'$_/' => " . (defined $uploads->{$_} ? "now - $uploads->{$_} * 86400" : 'nil') } sort keys %$uploads;
    my $list = join ', ', map { "'$_/'" } @$keep;
    open my $ruby, '-|', 'ruby', '-e', "require '$tools/stale_releases'; now = Time.at(1_800_000_000); puts stale_releases({ $hash }, keep: [$list], now: now)"
        or die "ruby: $!";
    my @out = <$ruby>;
    close $ruby or die 'ruby failed';
    chomp @out;
    return [ sort @out ];
}

is_deeply(deleted({ a => 0, b => 3, c => 29.9 }, []), [], 'a release from this month stays');
is_deeply(deleted({ a => 1, b => 30.1, c => 400 }, []), [ 'b/', 'c/' ], 'an older one goes');
is_deeply(deleted({ a => 31, b => 60, c => 90 }, [ 'a', 'b' ]), ['c/'], '... unless it is one of the latest');
is_deeply(deleted({ a => undef, b => 31 }, []), ['b/'], 'one with no known date stays');
is_deeply(deleted({}, ['a']), [], 'nothing there, nothing to delete');

open my $source, '<', "$tools/asset_pipeline.rb" or die $!;
my $pipeline = do { local $/ = undef; <$source> };
close $source;
like($pipeline, qr/stale = stale_releases\(uploaded_at, keep: keep\)/, 'and that is what the build deletes');
is(system("ruby -c $tools/asset_pipeline.rb >/dev/null"), 0, 'which is valid ruby');

done_testing();
