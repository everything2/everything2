#!/usr/bin/perl -w
#
# A change that goes through runs once. NodeBase::transactionWrap tries again only when its code
# fails, and saving a member's settings, which uses it, writes the row one time.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use TestSeed;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;
END { TestSeed::cleanup($DB) if $DB }

my $runs = 0;
ok($DB->transactionWrap(sub { $runs++; return 1 }), 'reports success');
is($runs, 1, 'and ran once');

$runs = 0;
ok($DB->transactionWrap(sub { die "not yet\n" if ++$runs < 3; return 1 }), 'succeeds on the third try');
is($runs, 3, 'and stops there');

$runs = 0;
ok(!$DB->transactionWrap(sub { $runs++; die "never\n" }), 'reports a change that never goes through');
is($runs, 5, 'after five tries');
ok($DB->{dbh}->{AutoCommit}, 'the connection is ready for the next request');

my $made = TestSeed::make_user($DB, $APP, label => 'savesonce');
my $id   = int($made->{node_id});
my $user = $DB->getNodeById($id, 'force');
my $seen = $DB->sqlSelect('lasttime', 'user', "user_id=$id");
my $vars = Everything::Settings->of($user);
$vars->{t366} = 'kept';
{
    my $writes = 0;
    my $update = \&Everything::NodeBase::updateNode;
    no warnings 'redefine';
    local *Everything::NodeBase::updateNode = sub { $writes++; return $update->(@_) };
    Everything::Settings->save($user, $vars);
    is($writes, 1, 'a settings save writes once');
}
is(Everything::Settings->of($DB->getNodeById($id, 'force'))->{t366}, 'kept', 'the setting is saved');
is($DB->sqlSelect('lasttime', 'user', "user_id=$id"), $seen, 'the last sign-in time is untouched');

done_testing();
