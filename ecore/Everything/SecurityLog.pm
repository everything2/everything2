package Everything::SecurityLog;

use strict;
use warnings;
use Everything::Globals;

=head1 NAME

Everything::SecurityLog - the security log: writing it, reading it, and the kinds of event in it

=head1 SYNOPSIS

  use Everything::SecurityLog qw(SECLOG_ACCOUNT_LOCK);

  Everything::SecurityLog->record(SECLOG_ACCOUNT_LOCK, $admin, "[$name]'s account was locked", $account);

=head1 DESCRIPTION

The security log (C<seclog>) historically keyed every event off C<seclog_node>, a
node id used as the event category. That tied the log to node identity: nuking a
node orphaned its rows and could silently stop logging. This module replaces that
with a stable enum stored in C<seclog.seclog_event>; writers pass a C<SECLOG_*>
constant.

The registry is B<append-only>. The C<id> of each event is persisted in ~2M rows --
B<never renumber an id and never reuse one>. Retire an event by leaving its id in
place, not by deleting the row.

Each event carries:

  id     - the smallint written to seclog.seclog_event. STABLE / append-only.
  key    - symbolic constant (exported as SECLOG_<KEY>) for writers.
  desc   - human label shown by the security monitor.
  group  - monitor section.

(The transitional C<titles>/C<nodes> mapping fields and C<event_for_title> /
C<event_for_node> were removed in #4272 once every caller passed a SECLOG_* constant
directly -- see docs/seclog-decoupling-design.md.)

=cut

# id 0 is reserved for LEGACY_UNKNOWN (the seclog_event column default), so every
# pre-backfill row is validly "unclassified".
my @EVENTS = (
  { id => 0,  key => 'LEGACY_UNKNOWN',        desc => 'Legacy / unclassified', group => 'legacy'   },
  { id => 1,  key => 'USER_SIGNUP',           desc => 'User Signup',           group => 'accounts' },
  { id => 2,  key => 'USER_DELETION',         desc => 'User Deletions',        group => 'accounts' },
  { id => 3,  key => 'ACCOUNT_LOCK',          desc => 'Account Lockings',      group => 'accounts' },
  { id => 4,  key => 'ACCOUNT_UNLOCK',        desc => 'Account Unlockings',    group => 'accounts' },
  { id => 5,  key => 'MASSACRE',              desc => 'Kill reasons',          group => 'content'  },
  { id => 6,  key => 'PASSWORD_RESET',        desc => 'Password resets',       group => 'accounts' },
  { id => 7,  key => 'WHEEL_OF_SURPRISE',     desc => 'Wheel of Surprise',     group => 'giftshop' },
  { id => 8,  key => 'IP_BLACKLIST',          desc => 'IP Blacklist',          group => 'abuse'    },
  { id => 9,  key => 'IP_BLACKLIST_MASS',     desc => 'Mass IP Blacklist',     group => 'abuse'    },
  { id => 10, key => 'NODENOTE',              desc => 'Node Notes',            group => 'content'  },
  { id => 11, key => 'VOTES_PURCHASED',       desc => 'Votes Bought',          group => 'giftshop' },
  { id => 12, key => 'VOTES_GIVEN',           desc => 'Votes Given Away',      group => 'giftshop' },
  { id => 13, key => 'VOTES_REFILL',          desc => 'Vote refills',          group => 'xp'       },
  { id => 14, key => 'CHINGS_PURCHASED',      desc => 'Chings Bought',         group => 'giftshop' },
  { id => 15, key => 'CHING_GIVEN',           desc => 'Chings Given Away',     group => 'giftshop' },
  { id => 16, key => 'STARS_AWARDED',         desc => 'Stars Awarded',         group => 'giftshop' },
  { id => 17, key => 'EGGS_GIVEN',            desc => 'Eggs Given Away',       group => 'giftshop' },
  { id => 18, key => 'BLESS',                 desc => 'Blessings',             group => 'xp'       },
  { id => 19, key => 'BESTOW_VOTES',          desc => 'Vote bestowings',       group => 'xp'       },
  { id => 20, key => 'COOLS_BESTOWED',        desc => 'C! bestowings',         group => 'xp'       },
  { id => 21, key => 'SUPERBLESS',            desc => 'SuperBless',            group => 'xp'       },
  { id => 22, key => 'XP_SUPERBLESS',         desc => 'XP SuperBless',         group => 'xp'       },
  { id => 23, key => 'XP_RECALC',             desc => 'XP Recalculations',     group => 'xp'       },
  { id => 24, key => 'SANCTIFY',              desc => 'Sanctifications',       group => 'xp'       },
  { id => 25, key => 'RESURRECTION',          desc => 'Resurrections',         group => 'content'  },
  { id => 26, key => 'PARAMETER_CHANGE',      desc => 'Parameter changes',     group => 'system'   },
  { id => 27, key => 'CATBOX_FLUSH',          desc => 'Catbox flushes',        group => 'chat'     },
  { id => 28, key => 'WRITEUP_INSURANCE',     desc => 'Writeup insurance',     group => 'content'  },
  { id => 29, key => 'WRITEUP_REPARENT',      desc => 'Writeup reparentings',  group => 'content'  },
  { id => 30, key => 'SUSPENSION',            desc => 'Suspensions',           group => 'accounts' },
  { id => 31, key => 'GIFTSHOP_TOPIC',        desc => 'Topic changes',         group => 'giftshop' },
  { id => 32, key => 'WEBSTERBLESS',          desc => 'Websterbless',          group => 'xp'       },
  { id => 33, key => 'ENRICHIFY',             desc => 'Enrichify',             group => 'xp'       },
  { id => 34, key => 'NODE_REMOVE',           desc => 'Node removals',         group => 'content'  },
  { id => 35, key => 'PUNCH_THYSELF',         desc => 'Self-punches (GP sink)',group => 'xp'       },
  { id => 36, key => 'NODE_EDIT',             desc => 'Node edits (admin)',    group => 'system'   },
  { id => 37, key => 'USER_IMAGE_MODERATION', desc => 'User image moderation', group => 'content'  },
  { id => 38, key => 'ACCOUNT_LINK_REQUEST',  desc => 'Reset/activation link requests', group => 'accounts' },
  { id => 39, key => 'FAILED_SIGNIN',         desc => 'Failed sign-ins',       group => 'accounts' },
  { id => 40, key => 'EMAIL_CHANGE',          desc => 'Email changes',         group => 'accounts' },
  { id => 41, key => 'WRITEUP_REORDER',       desc => 'Writeup reorderings',   group => 'content'  },
  { id => 42, key => 'USERGROUP_MEMBERS',     desc => 'Usergroup members',     group => 'accounts' },
);

my (%BY_ID, %BY_KEY);
for my $e (@EVENTS) {
  $BY_ID{ $e->{id} }   = $e;
  $BY_KEY{ $e->{key} } = $e;
}

sub all { return @EVENTS }

sub by_id  { my ($class, $id)  = @_; return $BY_ID{ $id  // -1 } }
sub by_key { my ($class, $key) = @_; return $BY_KEY{ $key // '' } }

sub id_for_key { my ($class, $key) = @_; my $e = $BY_KEY{ $key // '' }; return defined $e ? $e->{id} : undef }

sub description { my ($class, $id) = @_; my $e = $BY_ID{ $id // -1 }; return defined $e ? $e->{desc}  : 'Unknown' }
sub group       { my ($class, $id) = @_; my $e = $BY_ID{ $id // -1 }; return defined $e ? $e->{group} : 'legacy'  }

=head1 METHODS

=head2 record($event, $who, $details, $about)

Write an entry. C<$who> did it, and C<$about> is the account or node it was done to, if there is one: both are node
objects or ids. Without a C<$who> the site did it itself, and that's root. The details are cut at 255 characters.
Returns the entry's id.

=cut

sub record
{
  my ($class, $event, $who, $details, $about) = @_;
  return unless defined $event;
  my ($who_id, $about_id) = map { ref $_ ? $_->node_id : $_ } $who, $about;
  return $class->DB->sqlInsert('seclog', {
    seclog_event   => $event,
    seclog_user    => $who_id || $class->DB->getNode('root', 'user')->{node_id},
    seclog_subject => $about_id,
    seclog_details => defined $details ? substr($details, 0, 255) : undef,
  });
}

=head2 record_failed_signin($account, $ip)

A sign-in with the wrong password, or without C<$account> with a name nobody has. It says the address and never the
name or the password that were typed: people type one in the place of the other. Whatever goes wrong with it, the
sign-in goes on. Returns true if it was written.

=cut

sub record_failed_signin
{
  my ($class, $account, $ip) = @_;
  my $details = ($ip || 'unknown address') . ($account ? '' : ' (no such account)');
  my $ok = eval { $class->record($class->id_for_key('FAILED_SIGNIN'), $class->CONF->guest_user, $details, $account); 1 };
  $class->devLog("record_failed_signin: $@") unless $ok;
  return $ok;
}

=head2 counts()

Every kind of event, with how many entries it has: C<[ { event_id, key, name, group, count } ]>.

=cut

sub counts
{
  my ($class) = @_;
  my %count = map { $_->{seclog_event} => $_->{n} }
    @{ $class->DB->{dbh}->selectall_arrayref('SELECT seclog_event, COUNT(*) AS n FROM seclog GROUP BY seclog_event', { Slice => {} }) };
  return [ map { {
    event_id => $_->{id},
    key      => $_->{key},
    name     => $_->{desc},
    group    => $_->{group},
    count    => int($count{ $_->{id} } // 0),
  } } $class->all ];
}

=head2 entries($event, $offset, $limit)

One kind's entries, newest first, and how many there are:
C<{ entries =E<gt> [ { subject_id, subject_title, user_id, user_title, time, details } ], total }>.

=cut

sub entries
{
  my ($class, $event, $offset, $limit) = @_;
  my $DB = $class->DB;
  my $rows = $DB->{dbh}->selectall_arrayref('SELECT * FROM seclog WHERE seclog_event=? ORDER BY seclog_time DESC LIMIT ?, ?',
    { Slice => {} }, $event, int($offset || 0), int($limit || 50));

  my @entries;
  foreach my $row (@$rows)
  {
    my ($about, $who) = map { $_ ? $DB->getNodeById($_, 'light') : undef } @$row{qw(seclog_subject seclog_user)};
    push @entries, {
      subject_id    => $about ? int($about->{node_id}) : 0,
      subject_title => $about ? $about->{title} : undef,
      user_id       => $who ? int($who->{node_id}) : 0,
      user_title    => $who ? $who->{title} : 'Unknown',
      time          => $row->{seclog_time},
      details       => $row->{seclog_details} || '',
    };
  }
  return { entries => \@entries, total => int($DB->sqlSelect('COUNT(*)', 'seclog', 'seclog_event=?', '', [$event])) };
}

# --- exported SECLOG_<KEY> constants for writers ---------------------------------
# Built from the registry via constant->import (no symbol-table poking / no `no strict`).
use Exporter 'import';
use constant ();   ## no critic (ProhibitConstantPragma)
our (@EXPORT_OK, %EXPORT_TAGS);
for my $e (@EVENTS) {
  my $name = "SECLOG_$e->{key}";
  constant->import( $name => $e->{id} );
  push @EXPORT_OK, $name;
}
$EXPORT_TAGS{events} = [ @EXPORT_OK ];

1;
