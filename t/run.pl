#!/usr/bin/perl -w

use lib qw(/var/libraries/lib/perl5);
use strict;
$| = 1;  # Autoflush STDOUT
use File::Basename;
use Cwd 'abs_path';
use TAP::Harness;
use File::Find;

# Set alternate log location for test runner to avoid conflicts with Apache process
$ENV{E2_DEV_LOG} = "/tmp/test-runner.log";

# Auto-detect number of CPU cores for parallel testing
# Use most available cores since race-prone tests run separately in serial group
# Formula: cores - 2 (leave 2 for Apache and MySQL)
my $num_cores = get_cpu_count();
my $parallel_jobs = $num_cores - 2;
$parallel_jobs = 2 if $parallel_jobs < 2;  # Minimum of 2 jobs
$parallel_jobs = $ENV{TEST_JOBS} if defined $ENV{TEST_JOBS};  # Allow override via env var

print "Running tests with $parallel_jobs parallel jobs (detected $num_cores cores)\n";

my $testfiles;
my $dirname = dirname(abs_path($0));
my $wanted = sub {$testfiles->{$File::Find::name}=1 if /\.t$/ and not /\legacy\//};

find({wanted => $wanted, no_chdir => 1}, $dirname);

# Tests that must run sequentially due to shared database state
# These tests delete/modify global data (public messages, etc.) and cause race conditions
# Also includes tests that share user accounts (normaluser1, normaluser2) to avoid session conflicts
my %serial_tests = (
    "$dirname/004_usergroups.t" => 1,     # Creates/modifies usergroups (conflicts with message tests)
    "$dirname/008_message_clean_whitespace.t" => 1, # Inserts/asserts message rows; races with other message tests under -j2
    "$dirname/032_messages_api.t" => 1,    # Inserts/deletes messages + outbox; races with other message tests under -j2
    "$dirname/036_online_only_messages.t" => 1, # Modifies message table, creates usergroups
    "$dirname/038_chatter_api.t" => 1,    # Modifies message table (public chatter)
    "$dirname/039_message_outbox.t" => 1, # Modifies message table (outbox entries)
    "$dirname/042_usergroup_messages.t" => 1, # Modifies message table, creates usergroups
    "$dirname/043_message_ignores_delivery.t" => 1, # Modifies messageignore table (root/guest user), creates usergroups
    "$dirname/044_message_block_notifications.t" => 1, # Modifies messageignore table (root/guest user)
    "$dirname/058_notification_preferences_isolation.t" => 1, # Reads/writes user VARS; asserts cross-call preservation which races with other VARS-mutating tests
    "$dirname/193_ugma_api.t" => 1,       # Sets root's ugma_resettime VARS and asserts it persisted; root must be an edev admin so it can't use a throwaway user -> races with other root VARS-writers (same class as 058)
    "$dirname/097_superbless_api.t" => 1, # Self-bestow subtest sets root's VARS and asserts other vars preserved; root must be admin (can't use a throwaway user) -> races with other root VARS-writers (same class as 193)
    "$dirname/221_api_access_rules.t" => 1, # Inserts public chatter rows (same class as 038) and uses normaluser1's drafts (same class as 065)
    "$dirname/026_test_room_cleaning.t" => 1, # Empties the room table and runs refresh_members, which drops every room row for users not recently active (including other tests' online throwaway users)
    "$dirname/049_notifications.t" => 1, # Deletes broadcast notification rows and asserts visibility from root's VARS (same class as 058)
    "$dirname/034_poll_api.t" => 1,       # Votes on a poll it makes current; making another poll current (070, 243) closes it
    "$dirname/070_polls_api.t" => 1,      # Makes a poll current, which closes the site's current poll (same class as 034)
    "$dirname/243_poll_changes_all_workers.t" => 1, # Makes a poll current (same class as 034/070)
    "$dirname/307_new_poll_notification.t" => 1, # Makes a poll current (same class as 034/070)
    "$dirname/165_guestchrome_cache.t" => 1, # Stashes a stale-build guest chrome, which 166 (asserts a current one) can read
    "$dirname/490_small_fixes.t" => 1,    # Takes the guest chrome's build lock and asserts nobody has it (same class as 165)
    "$dirname/185_penny_jar_api.t" => 1,  # Sets the shared penny jar and asserts what is in it; 401 gives and takes one
    "$dirname/279_cron_achievements.t" => 1, # Runs the achievements cron job, which checks every recently seen member (other tests' throwaway users too)
    "$dirname/250_nodetype_permissions.t" => 1, # Compares every nodetype's permission-group members on the page with the DB; 157 and others add throwaway Content Editors members meanwhile
    "$dirname/293_universal_message_ticker.t" => 1, # Inserts public chatter rows (same class as 038) and adds a room to the room topics setting (088 rewrites it)
);

# Separate serial and parallel tests
my @serial = grep { $serial_tests{$_} } sort {$a cmp $b} keys %$testfiles;
my @parallel = grep { !$serial_tests{$_} } sort {$a cmp $b} keys %$testfiles;

my $total_errors = 0;

# Detect if Devel::Cover is loaded and prepare coverage options for child processes
my @coverage_switches;
if ($INC{'Devel/Cover.pm'}) {
    # Devel::Cover is loaded, propagate it to test subprocesses
    my $cover_db = $ENV{DEVEL_COVER_DB_FORMAT} || '/var/everything/coverage/cover_db';
    push @coverage_switches,
        '-MDevel::Cover=-db,' . $cover_db .
        ',-ignore,^/var/everything/t/,-ignore,^/var/libraries/,-silent,1';
}

# Run serial tests first (sequentially)
if (@serial) {
    print "\n--- Running " . scalar(@serial) . " tests serially (shared database state) ---\n";
    my $serial_harness = TAP::Harness->new({
        jobs => 1,
        verbosity => -1,  # -1 = quiet (only show summary), 0 = normal, 1 = verbose
        lib => ['/var/libraries/lib/perl5', '/var/everything/ecore'],
        (@coverage_switches ? (switches => \@coverage_switches) : ()),
    });
    my $serial_result = $serial_harness->runtests(@serial);
    $total_errors += $serial_result->has_errors ? 1 : 0;
}

# Run parallel tests (concurrently)
if (@parallel) {
    print "\n--- Running " . scalar(@parallel) . " tests in parallel ---\n";
    my $parallel_harness = TAP::Harness->new({
        jobs => $parallel_jobs,
        verbosity => -1,  # -1 = quiet (only show summary), 0 = normal, 1 = verbose
        lib => ['/var/libraries/lib/perl5', '/var/everything/ecore'],
        (@coverage_switches ? (switches => \@coverage_switches) : ()),
    });
    my $parallel_result = $parallel_harness->runtests(@parallel);
    $total_errors += $parallel_result->has_errors ? 1 : 0;
}

exit($total_errors);

sub get_cpu_count {
    # Try nproc first (most reliable)
    my $nproc = `nproc 2>/dev/null`;
    chomp $nproc;
    return int($nproc) if $nproc && $nproc =~ /^\d+$/;

    # Fall back to /proc/cpuinfo
    if (open my $fh, '<', '/proc/cpuinfo') {
        my $count = 0;
        while (<$fh>) {
            $count++ if /^processor\s*:/;
        }
        close $fh;
        return $count if $count > 0;
    }

    # Default to 1 if detection fails
    return 1;
}

