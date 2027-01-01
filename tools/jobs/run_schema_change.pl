#!/usr/bin/perl
#
# run_schema_change.pl -- bring production's tables up to db/schema, with sqitch. Launched by
# tools/aws/run-schema-change.sh, which attaches this checkout's db/schema, so it's the plan you have in front
# of you that's applied, whatever version the site is on. See docs/schema-and-fixtures.md.
#
# E2_SCHEMA_DO
#   status     what has been applied and what hasn't, with the SQL of what hasn't
#   deploy     applies it, one change at a time. One that fails, or whose verify script does, is reverted
#   baseline   once: records the baseline as applied, since production had those tables first
#
# The site's image has no sqitch, so this installs Ubuntu's in the task's own container, which goes with the task.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use File::Temp qw(tempdir);
use MIME::Base64 qw(decode_base64);
use Everything;

$| = 1;
my $do = $ENV{E2_SCHEMA_DO} || 'status';
die "[schema] E2_SCHEMA_DO is status, deploy or baseline, not '$do'\n" unless $do =~ /\A(?:status|deploy|baseline)\z/;

initEverything 'everything';
my $conf = $Everything::CONF;
my $dir  = tempdir(CLEANUP => 1);

mkdir "$dir/schema" or die "[schema] $dir/schema: $!\n";
my $packed = decode_base64(do { local $/ = undef; <DATA> } // '');
open my $tar, '|-', 'tar', '-xzf', '-', '-C', "$dir/schema" or die "[schema] tar: $!\n";
binmode $tar;
print {$tar} $packed;
close $tar or die "[schema] no db/schema came with this: launch it with tools/aws/run-schema-change.sh\n";
chdir "$dir/schema" or die "[schema] $dir/schema: $!\n";

# An ALTER that has to wait for a table holds up everybody who comes after it, so the mysql that sqitch runs gives
# up after ten seconds instead. Then it can be tried again.
open my $cnf, '>', "$dir/.my.cnf" or die "[schema] .my.cnf: $!\n";
print {$cnf} qq([mysql]\ninit-command="SET SESSION lock_wait_timeout = 10"\n);
close $cnf;
@ENV{qw(HOME SQITCH_PASSWORD SQITCH_USER_NAME SQITCH_USER_EMAIL DEBIAN_FRONTEND)} = ($dir, $conf->everypass, 'everything2', 'everything2@localhost', 'noninteractive');
delete $ENV{PERL5LIB};

if (system 'command -v sqitch >/dev/null') {
  print "[schema] installing sqitch\n";
  system("(apt-get update -qq && apt-get install -y -qq --no-install-recommends sqitch libdbd-mariadb-perl) > $dir/apt.log 2>&1") == 0
    or do { system "tail -20 $dir/apt.log"; die "[schema] couldn't install sqitch\n" };
}

my $target = sprintf 'db:mysql://%s@%s:%d/%s', $conf->everyuser, $conf->everything_dbserv, $conf->everything_dbport || 3306, $ENV{E2_SCHEMA_DATABASE} || $conf->database;
my $registry = $ENV{E2_SCHEMA_REGISTRY} || 'sqitch';
sub sqitch { my ($command, @arguments) = @_; return system('sqitch', $command, '--target', $target, '--registry', $registry, @arguments) == 0 }

my $dbh = $DB->getDatabaseHandle;
my ($known) = $dbh->selectrow_array('SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = ? AND table_name = ?', undef, $registry, 'changes');
my %applied = $known ? map { $_ => 1 } @{ $dbh->selectcol_arrayref("SELECT `change` FROM `$registry`.changes WHERE project = 'everything'") } : ();
my @plan = do {
  open my $in, '<', 'sqitch.plan' or die "[schema] sqitch.plan: $!\n";
  map { /\A([a-z]\w*)\s/ ? $1 : () } <$in>;
};
my @waiting = grep { !$applied{$_} } @plan;

if ($do eq 'baseline') {
  die "[schema] there are records already: ", join(', ', sort keys %applied), "\n" if %applied;
  sqitch('deploy', '--log-only', '--to', $plan[0]) or die "[schema] couldn't record the baseline\n";
  sqitch('verify', '--to', $plan[0]) or die "[schema] the baseline is recorded, but its verify script fails\n";
  print "[schema] recorded: $plan[0]\n";
  exit 0;
}

print "[schema] applied: ", (join(', ', grep { $applied{$_} } @plan) || 'nothing'), "\n";
print "[schema] waiting: ", (join(', ', @waiting) || 'nothing'), "\n";
foreach my $change (@waiting) {
  last if $change eq $plan[0];
  open my $in, '<', "deploy/$change.sql" or die "[schema] deploy/$change.sql: $!\n";
  print "\n", <$in>;
}
print "\n";
die "[schema] the baseline isn't recorded yet: run-schema-change.sh baseline --apply\n" unless $applied{ $plan[0] };
exit 0 if $do eq 'status' || !@waiting;

# --mode change: when one fails, the ones before it stay
sqitch('deploy', '--verify', '--mode', 'change') or die "[schema] stopped. What was applied before it is; run status to see\n";
print "[schema] done\n";
