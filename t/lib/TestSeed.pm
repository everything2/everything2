package TestSeed;

use strict;
use warnings;
use Everything;
use Everything::Settings;

=head1 NAME

TestSeed - dedicated throwaway users for prove -j4 isolation (#4267)

=head1 SYNOPSIS

    use lib "$FindBin::Bin/lib";
    use TestSeed;

    my $author = TestSeed::make_user($DB, $APP, label => 'author', experience => 50000, numwriteups => 100, GP => 100);
    my $voter  = TestSeed::make_user($DB, $APP, label => 'voter',  votesleft => 100, experience => 50000);

    END { TestSeed::cleanup($DB); }

=head1 DESCRIPTION

Tests must not mutate shared seed users (normaluser1..30, root, genericdev,
Cool Man Eddie, e2e_*, ...) -- under C<prove -j4> two workers touching the same
user race each other. This helper hands out uniquely-named throwaway users
(name includes the PID so concurrent workers never collide) and nukes them all
in one C<cleanup> call.

Rules of thumb (t/run.pl runs most tests in parallel against one database):

=over

=item * Anything a test writes and then asserts belongs to a throwaway: GP, karma,
experience, votes, VARS, passwords, rooms, locks. Pass the throwaway's C<title> where
an API takes a username.

=item * Never write back a whole shared node (C<updateNode>/C<< Everything::Settings->save >> on root or a
seed user): the stale copy overwrites other tests' changes. Use a targeted
C<sqlUpdate> on the one column if a shared user really must change.

=item * Tests that wipe or sweep global rows (the room table, broadcast
notifications, public chatter) or need root's own VARS go in C<%serial_tests> in
t/run.pl, with a comment saying why.

=back

=head2 What a test leaves behind

With this module loaded, every node the test's process makes is deleted when it ends, unless the test has done so
itself: leftovers add up in a development database, and other tests come across them. A day's log stays, and so does an
e2node somebody else has written in meanwhile.

=head2 make_user($DB, $APP, %opts)

Creates a real, dedicated user node and returns its (hashref) node. Options:

    label       - short tag woven into the unique title (default 'u')
    GP          - starting GP            (user-table column)
    experience  - starting experience    (user-table column; drives level)
    votesleft   - starting votesleft     (user-table column)
    numwriteups - VARS numwriteups       (also drives level)
    online      - if true, insert a room row so online-only delivery reaches it, and (unless
                  lasttime is given) mark them active now: the refresh-rooms job drops the room
                  row of anyone not recently active, and dev runs it every 5 minutes
    password    - a plain-text password the user can sign in with
    email       - the account's email address
    lasttime    - last sign-in time (default NULL: never signed in)

Like a real account, the user is its own author (so self-edits are allowed).

Only the user-table PK is NOT NULL-without-default, so the partial insert is
safe; every other column defaults to 0 and lasttime is NULL (never-logged-in).

=head2 cleanup($DB)

Nukes every user make_user created this run (skip_maintenance so user_delete
doesn't securityLog the unset global USER) and clears side rows. Idempotent.

=cut

my @CREATED;
my $SEQ = 0;

# Every node this process makes
my ($PID, @MADE) = ($$);
{
    no warnings 'redefine';
    my $insert = \&Everything::NodeBase::insertNode;
    *Everything::NodeBase::insertNode = sub { my $id = $insert->(@_); push @MADE, $id if $id && $$ == $PID; return $id };
}

END {
    my $DB = $Everything::DB;
    if ($0 =~ /\.t\z/ && $$ == $PID && @MADE && $DB) {    # not for a browser test, which makes a user here and then signs in as them
        local $?;    # it's the test's result
        eval { cleanup($DB); 1 } or warn "TestSeed: $@";
        foreach my $id (reverse @MADE) {
            my $node = eval { $DB->getNodeById($id, 'force') } or next;
            next if $node->{type}{title} eq 'e2node' && ($node->{title} =~ /^\w+ \d+, \d{4}$/ || $DB->sqlSelect('COUNT(*)', 'nodegroup', "nodegroup_id=$id"));
            eval { $DB->nukeNode($node, -1, 1, 1); 1 } or warn "TestSeed: $node->{title} is still there: $@";
        }
    }
}

sub make_user {
    my ($DB, $APP, %o) = @_;
    my $label = $o{label} // 'u';
    my $root  = $DB->getNode('root', 'user');

    # Hyphens (not underscores) so the name is /msg-addressable: the /msg command
    # converts underscores to spaces, which would break delivery to these users.
    # Callers can override with title => '...'.
    # Skip a name still held by a user that an interrupted run with the same PID left behind.
    # Keep these names short: some tests copy them into user.nick, which holds 20 characters.
    my $title = $o{title};
    until (defined $title) {
        my $try = "e2eseed-${label}-${$}-" . $SEQ++;
        $title = $try unless $DB->sqlSelect('COUNT(*)', 'node', 'title=' . $DB->quote($try));
    }
    my $uid   = $DB->insertNode($title, 'user', $root, undef, 1);
    return undef unless $uid;
    push @CREATED, $uid;

    # Materialize the user row explicitly (insertNode is unreliable cold).
    $DB->sqlDelete('user', "user_id=$uid");
    my %row = (user_id => $uid);
    $row{GP}         = $o{GP}         if defined $o{GP};
    $row{experience} = $o{experience} if defined $o{experience};
    $row{votesleft}  = $o{votesleft}  if defined $o{votesleft};
    $row{email}      = $o{email}      if defined $o{email};
    $row{lasttime}   = $o{lasttime}   if defined $o{lasttime};
    $row{-lasttime}  = 'NOW()'        if $o{online} && !defined $o{lasttime};
    if (defined $o{password}) {
        @row{qw(passwd salt)} = Everything::Password::create($o{password});
    }
    $DB->sqlInsert('user', \%row);
    $DB->sqlUpdate('node', { author_user => $uid }, "node_id=$uid");

    $DB->sqlInsert('room', { member_user => $uid }) if $o{online};

    $DB->getNodeById($uid, 'force');
    my $n = $DB->getNode($uid);

    if ($o{numwriteups}) {
        my $v = Everything::Settings->of($n);
        $v->{numwriteups} = $o{numwriteups};
        Everything::Settings->save($n, $v);
        $DB->updateNode($n, -1);
    }

    return $DB->getNode($n->{node_id});
}

sub created_ids { return @CREATED; }

sub cleanup {
    my ($DB) = @_;
    return unless $DB;
    for my $uid (@CREATED) {
        my $n = $DB->getNodeById($uid, 'force');
        $DB->nukeNode($n, -1, 0, 1) if $n;
        $DB->sqlDelete('user', "user_id=$uid");
        $DB->sqlDelete('room', "member_user=$uid");
        $DB->sqlDelete('message',       "for_user=$uid OR author_user=$uid");
        $DB->sqlDelete('messageignore', "messageignore_id=$uid OR ignore_node=$uid");
    }
    @CREATED = ();
    return;
}

1;
