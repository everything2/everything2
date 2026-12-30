#!/usr/bin/perl -w
#
# Settings can be saved with nobody signed in, as the nightly jobs do, without a warning. When the
# signed-in member's own settings are saved, the request sees the new ones.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use Everything::HTML;
use TestSeed;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB }

my $made = TestSeed::make_user($DB, $APP, label => 'savedbyjob');
my $id   = int($made->{node_id});

sub save {
    my ($value) = @_;
    my $user = $DB->getNodeById($id, 'force');
    Everything::Settings->save($user, { %{ Everything::Settings->of($user) }, t390 => $value });
    return Everything::Settings->of($DB->getNodeById($id, 'force'))->{t390};
}

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, @_ };

foreach my $nobody (undef, {}) {
    local $Everything::HTML::USER = $nobody;
    local $Everything::HTML::VARS = { kept => 1 };
    my $value = $nobody ? 'empty' : 'nobody';
    is(save($value), $value, "saved ($value)");
    is_deeply($Everything::HTML::VARS, { kept => 1 }, 'and nobody else\'s settings are touched');
}

{
    local $Everything::HTML::USER = $DB->getNodeById($id);
    local $Everything::HTML::VARS = {};
    is(save('mine'), 'mine', 'saved by the member');
    is($Everything::HTML::VARS->{t390}, 'mine', 'and the request sees it');
}

is_deeply(\@warnings, [], 'without a warning');

done_testing();
