#!/usr/bin/perl
#
# seclog_subjects.pl -- ONE-OFF backfill (#4279). Fills in seclog.seclog_subject, the account or
# node a security log entry is about, on old entries that only name it in their text.
#
# An entry is filled in only when its text leads to exactly one node that exists now:
#   - accounts: the exact name, on an account that already existed when the entry was written
#   - entries that give a node id: that node, if it still has the name in the text
#   - removed writeups: the writeup whose "Removed by" node note was written at the same moment
#   - other writeups: the exact title by the exact author
#   - moved writeups: the e2node they were moved to, as the site records it now
#   - parameters and node notes: the only node with that exact title
# Everything else is counted with the reason and left alone.
#
# Runs via the maintenance-job facility (cron/run_s3_job.pl; see docs/maintenance-jobs.md):
#   tools/aws/run-fargate-job.sh tools/jobs/seclog_subjects.pl              # dry run: counts only
#   tools/aws/run-fargate-job.sh tools/jobs/seclog_subjects.pl E2_APPLY=1   # fills them in
#
# Env:
#   E2_APPLY=1             write the subjects (otherwise a dry run that changes nothing)
#   E2_SECLOG_EVENTS=3,4   only these event ids (Everything::SecurityLog)
#   E2_SECLOG_AFTER=n      only entries with a higher seclog_id
#
# Only seclog_subject is ever written, and only where it's empty, so running it again is safe and
# picks up where a stopped run left off. Entries' text is never printed.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Everything;
use Everything::SecurityLog qw(:events);

initEverything 'everything';

my $BATCH = 1000;
my $apply = $ENV{E2_APPLY} ? 1 : 0;
my $after = $ENV{E2_SECLOG_AFTER} // 0;
die "[seclog_subjects] E2_SECLOG_AFTER must be a seclog_id\n" unless $after =~ /\A\d+\z/;

my $dbh = $DB->getDatabaseHandle();
local $dbh->{RaiseError} = 1;
local $dbh->{PrintError} = 0;

my %TYPE = map { $_ => $DB->getType($_)->{node_id} } qw(user writeup draft e2node);

# What each event's text looks like, over the years. The named captures say what was found.
my $SHOP     = qr/ at the \[E2 Gift Shop\]/;
my @BLESSED  = (qr/\A(?<user>.+?) was (?:super)?blessed -?\d+ ?(?:xp|gp) by /i,
                qr/ hugged (?<user>.+?) using the \[/,
                qr/ \[Websterbless\|Websterblessed\] (?<user>.+) with -?\d+ GP/);
my @BESTOWED = (qr/\A(?<user>.+?) was given -?\d+ (?:votes?|cools?) by /);

my %PATTERNS = (
  SECLOG_USER_SIGNUP, [
    qr/\ACreated (?:new )?user:? (?:username )?<a [^>]*>(?<html>[^<]+)<\/a>/,
    qr/\ACreated new user: username (?<user>.+?), IP:/,
    qr/\A'?success create user \[(?<user>.+?)\] on /,
  ],
  SECLOG_ACCOUNT_LOCK,      [qr/\A(?<user>.+)'s account was locked by /],
  SECLOG_ACCOUNT_UNLOCK,    [qr/\A(?<user>.+)'s account was unlocked by /],
  SECLOG_MASSACRE,          [qr/\A\[(?<removed>.+?)\] by \[(?<author>[^\[\]]+)\] was (?:removed|killed)/],
  SECLOG_PASSWORD_RESET, [
    qr/\A(?<named>.+?) \((?<id>\d+)\) requested a passwd /,
    qr/ link requested for:? \[(?<user>.+?)\[user\]\]/,
  ],
  SECLOG_NODENOTE,          [qr/\A(?:created|removed) note on \[(?<any>.+?)\](?::|\z)/],
  SECLOG_VOTES_GIVEN,       [qr/ gave \d+ of their votes to (?<user>.+)$SHOP/],
  SECLOG_CHING_GIVEN,       [qr/ gave a C! to (?<user>.+)$SHOP/],
  SECLOG_STARS_AWARDED,     [qr/ gave an? .+? Star to \[(?<user>.+)\]$SHOP/, qr/ gave an? .+? Star to (?<user>.+)$SHOP/],
  SECLOG_EGGS_GIVEN,        [qr/ gave an easter egg to (?<user>.+)$SHOP/],
  SECLOG_BLESS,             \@BLESSED,
  SECLOG_SUPERBLESS,        \@BLESSED,
  SECLOG_XP_SUPERBLESS,     \@BLESSED,
  SECLOG_WEBSTERBLESS,      \@BLESSED,
  SECLOG_ENRICHIFY,         \@BLESSED,
  SECLOG_BESTOW_VOTES,      \@BESTOWED,
  SECLOG_COOLS_BESTOWED,    \@BESTOWED,
  SECLOG_XP_RECALC,         [qr/ recalculated (?<user>.+)'s XP\z/],
  SECLOG_SANCTIFY,          [qr/ sanctified (?<user>.+) with -?\d+ GP/],
  SECLOG_RESURRECTION,      [qr/\A(?<named>.+) \(id: (?<id>\d+)\) was raised from /],
  SECLOG_PARAMETER_CHANGE, [
    qr/\ASet parameter '.*?' (?:as|=) '.*' on (?:node )?'(?<any>.+)'\z/s,
    qr/\ADeleted parameter '.*?' from (?:node )?'(?<any>.+)'\z/s,
  ],
  SECLOG_WRITEUP_INSURANCE, [qr/ (?:un)?insured "(?<writeup>.+)" by (?<author>.+)\z/],
  SECLOG_WRITEUP_REPARENT, [
    qr/ was moved to \[(?<e2node>.+)\]\z/,
    qr/ -> '(?<e2node>.+)' \(from (?:e2node \d+|orphaned state)\)\z/,
  ],
  SECLOG_SUSPENSION,        [qr/\A(?<user>.+?) was (?:un)?suspended from /],
  SECLOG_NODE_REMOVE, [
    qr/ (?:removed|republished) "(?<writeup>.+)" by (?<author>.+?)(?::|\z)/,
    qr/\A(?<author>.+?) returned "(?<writeup>.+)" to drafts\z/,
  ],
);

my @events = sort { $a <=> $b } keys %PATTERNS;
if (length($ENV{E2_SECLOG_EVENTS} // '')) {
  my %only = map { $_ => 1 } split /\s*,\s*/, $ENV{E2_SECLOG_EVENTS};
  my @unknown = grep { !/\A\d+\z/ || !$PATTERNS{$_} } sort keys %only;
  die "[seclog_subjects] no subjects to find for event(s): @unknown\n" if @unknown;
  @events = grep { $only{$_} } @events;
}

# Titles as the pages link them.
sub from_html {
  my ($text) = @_;
  $text =~ s/&#(\d+);/chr $1/ge;
  $text =~ s/&lt;/</g;
  $text =~ s/&gt;/>/g;
  $text =~ s/&quot;/"/g;
  $text =~ s/&amp;/&/g;
  return $text;
}

# "Some title (idea)" -> "Some title"
sub without_type {
  my ($title) = @_;
  $title =~ s/ \([^()]+\)\z//;
  return $title;
}

# What an entry's text says it's about, or nothing.
sub read_entry {
  my ($entry) = @_;
  for my $pattern (@{ $PATTERNS{ $entry->{seclog_event} } }) {
    next unless ($entry->{seclog_details} // '') =~ $pattern;
    my %found = %+;
    $found{user} = from_html(delete $found{html}) if defined $found{html};
    return \%found;
  }
  return;
}

# The nodes with these titles or ids. MySQL ignores case and accents when it compares titles, so
# they're keyed by exact title here.
sub fetch_nodes {
  my ($column, $values, $types) = @_;
  my @values = keys %{{ map { $_ => 1 } @$values }};
  my @nodes;
  while (my @some = splice @values, 0, 500) {
    my $in = join ',', map { $dbh->quote($_) } @some;
    my $of_type = $types ? ' AND n.type_nodetype IN (' . join(',', @$types) . ')' : '';
    push @nodes, @{ $dbh->selectall_arrayref(
      "SELECT n.node_id, n.title, n.type_nodetype, n.createtime, a.title AS author
         FROM node n LEFT JOIN node a ON a.node_id = n.author_user
        WHERE n.$column IN ($in)$of_type", { Slice => {} }) };
  }
  my %by;
  push @{ $by{ $_->{$column} } }, $_ for @nodes;
  return \%by;
}

# The nodes that got a "Removed by" note within two seconds of each of these entries.
sub fetch_removed {
  my ($entries) = @_;
  my @moments = map { my $at = $_->{logged_at}; map { $at + $_ } -2 .. 2 } @$entries;
  my %noted;
  while (my @some = splice @moments, 0, 1000) {
    my $in = join ',', map { 'FROM_UNIXTIME(' . int($_) . ')' } @some;
    my $rows = $dbh->selectall_arrayref(
      "SELECT UNIX_TIMESTAMP(timestamp), nodenote_nodeid FROM nodenote
        WHERE timestamp IN ($in) AND notetext LIKE 'Removed by%'");
    $noted{ int $_->[0] }{ $_->[1] } = 1 for @$rows;
  }
  my %ids;
  for my $entry (@$entries) {
    my %near = map { %{ $noted{ $entry->{logged_at} + $_ } || {} } } -2 .. 2;
    $ids{ $entry->{seclog_id} } = [keys %near];
  }
  return \%ids;
}

# One of these nodes, as (node id), or (undef, why not). A node made after the entry was written
# is a different one with the same name; a day's grace covers old clocks.
sub the_only {
  my ($entry, @nodes) = @_;
  return (undef, 'nothing has that name now') unless @nodes;
  my @old_enough = grep { ($_->{createtime} // '') le $entry->{latest_created} } @nodes;
  return (undef, 'only something newer has that name') unless @old_enough;
  return (undef, 'more than one has that name') if @old_enough > 1;
  return $old_enough[0]{node_id};
}

# The subject of each entry: seclog_id => [node id] or [undef, why not].
sub find_subjects {
  my ($entries) = @_;
  my (%found, @users, @anything, @ids, @writeups, @e2nodes, @removed, %answer);

  for my $entry (@$entries) {
    my $about = $found{ $entry->{seclog_id} } = read_entry($entry) or next;
    push @users,    $about->{user}                                       if defined $about->{user};
    push @anything, $about->{any}                                        if defined $about->{any};
    push @ids,      $about->{id}                                         if defined $about->{id};
    push @writeups, $about->{writeup}, without_type($about->{writeup})   if defined $about->{writeup};
    push @e2nodes,  $about->{e2node}, without_type($about->{e2node})     if defined $about->{e2node};
    push @removed,  $entry                                               if defined $about->{removed};
  }

  my $noted    = fetch_removed(\@removed);
  my $user     = fetch_nodes(title => \@users, [$TYPE{user}]);
  my $any      = fetch_nodes(title => \@anything);
  my $by_id    = fetch_nodes(node_id => [@ids, map { @$_ } values %$noted]);
  my $writeup  = fetch_nodes(title => \@writeups, [@TYPE{qw(writeup draft)}]);
  my $e2node   = fetch_nodes(title => \@e2nodes, [$TYPE{e2node}]);

  for my $entry (@$entries) {
    my $id    = $entry->{seclog_id};
    my $about = $found{$id};
    my @answer;

    if (!$about) {
      @answer = (undef, "the text doesn't say");
    } elsif (defined $about->{user}) {
      @answer = the_only($entry, @{ $user->{ $about->{user} } || [] });
      # A new account is made in the same moment.
      if ($answer[0] && $entry->{seclog_event} == SECLOG_USER_SIGNUP) {
        my ($account) = grep { $_->{node_id} == $answer[0] } @{ $user->{ $about->{user} } };
        @answer = (undef, 'an older account has that name') if $account->{createtime} lt $entry->{earliest_created};
      }
    } elsif (defined $about->{id}) {
      my ($node) = @{ $by_id->{ int $about->{id} } || [] };
      # Old password requests without a name were logged against node 1.
      undef $node if $node && $entry->{seclog_event} == SECLOG_PASSWORD_RESET && $node->{type_nodetype} != $TYPE{user};
      @answer = !$node                              ? (undef, 'that node is gone')
              : $node->{title} ne $about->{named}   ? (undef, 'that node has another name now')
              :                                       $node->{node_id};
    } elsif (defined $about->{removed}) {
      my @nodes  = map { @{ $by_id->{$_} || [] } } @{ $noted->{$id} };
      my @theirs = grep { ($_->{author} // '') eq $about->{author} } @nodes;
      @theirs = grep { without_type($_->{title}) eq without_type($about->{removed}) } @theirs if @theirs > 1;
      @answer = @theirs == 1          ? $theirs[0]{node_id}
              : @theirs               ? (undef, 'more than one removal at that moment')
              : @nodes                ? (undef, "the note is on someone else's writeup")
              : @{ $noted->{$id} }    ? (undef, 'that node is gone')
              :                         (undef, 'no removal note from that moment');
    } elsif (defined $about->{writeup}) {
      # A removed writeup is a draft now, titled without its type.
      my $bare = without_type($about->{writeup});
      my @theirs = grep { ($_->{author} // '') eq $about->{author} } (
        @{ $writeup->{ $about->{writeup} } || [] },
        $bare eq $about->{writeup} ? () : grep { $_->{type_nodetype} == $TYPE{draft} } @{ $writeup->{$bare} || [] },
      );
      @answer = the_only($entry, @theirs);
    } elsif (defined $about->{e2node}) {
      my $bare = without_type($about->{e2node});
      @answer = the_only($entry, @{ $e2node->{ $about->{e2node} } || [] },
        $bare eq $about->{e2node} ? () : @{ $e2node->{$bare} || [] });
    } else {
      @answer = the_only($entry, @{ $any->{ $about->{any} } || [] });
    }
    $answer{$id} = \@answer;
  }
  return \%answer;
}

printf "[seclog_subjects] %s\n", $apply ? 'filling in subjects' : 'dry run: nothing is written';

my ($all_filled, $all_seen) = (0, 0);
for my $event (@events) {
  my ($last, $seen, $filled, %why) = ($after, 0, 0);

  while (1) {
    my $entries = $dbh->selectall_arrayref(
      "SELECT seclog_id, seclog_event, seclog_details, UNIX_TIMESTAMP(seclog_time) AS logged_at,
              seclog_time + INTERVAL 1 DAY AS latest_created,
              seclog_time - INTERVAL 1 DAY AS earliest_created
         FROM seclog
        WHERE seclog_event = ? AND seclog_id > ? AND seclog_subject IS NULL
        ORDER BY seclog_id LIMIT $BATCH", { Slice => {} }, $event, $last);
    last unless @$entries;
    $last  = $entries->[-1]{seclog_id};
    $seen += @$entries;

    my $answers = find_subjects($entries);
    my %subject;    # node id => the entries about it
    for my $id (sort { $a <=> $b } keys %$answers) {
      my ($node_id, $why_not) = @{ $answers->{$id} };
      if ($node_id) { push @{ $subject{$node_id} }, $id }
      else          { $why{$why_not}++ }
    }

    $dbh->begin_work if $apply;
    for my $node_id (sort { $a <=> $b } keys %subject) {
      my @about = @{ $subject{$node_id} };
      $filled += $apply
        ? $dbh->do('UPDATE seclog SET seclog_subject = ? WHERE seclog_subject IS NULL AND seclog_id IN ('
            . join(',', map { int } @about) . ')', undef, $node_id)
        : @about;
    }
    $dbh->commit if $apply;
  }

  $all_seen   += $seen;
  $all_filled += $filled;
  my $name = Everything::SecurityLog->by_id($event)->{desc};
  printf "[seclog_subjects] %-28s %8d without a subject, %8d %s\n", "$event $name", $seen, $filled,
    $apply ? 'filled in' : 'to fill in';
  printf "[seclog_subjects] %-28s %8d left: %s\n", '', $why{$_}, $_ for sort { $why{$b} <=> $why{$a} } keys %why;
}

printf "[seclog_subjects] %d of %d %s\n", $all_filled, $all_seen,
  $apply ? 'filled in' : 'to fill in (dry run: nothing written)';
