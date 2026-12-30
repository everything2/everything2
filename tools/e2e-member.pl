#!/usr/bin/perl
#
# Throwaway members for e2e specs (dev only).
#
#   e2e-member.pl create NAME [options]   make a member, print {"id":..,"name":..,...} as JSON
#   e2e-member.pl remove NAME...          remove members made here, and everything they left
#
# NAME must start with "e2e_tmp_" and be at most 20 characters (the sign-in limit). remove refuses any other name, so it can't touch a real
# or special account. Members sign in with password "blah".
#
# create options:
#   --xp N --gp N --karma N --level N    starting numbers (--level sets level_override)
#   --var KEY=VALUE                       a user var, repeatable (e.g. --var spin_wheel=999)
#   --writeups-this-month N               N published writeups this month, on one e2node
#   --cools-given N                       N C!s already given (rows for writeups that don't exist)
#   --writeup                             one writeup someone else can vote on or C!; its id, its
#                                         e2node's id and its writeuptype's id are in the output
#   --on-e2node ID                        put that writeup on this existing e2node instead of a new one
#   --reputation N                        give that writeup this reputation
#   --notify                              turn on their achievement notification
#   --follow NOTIFICATION                 turn on this notification by title, e.g. e2poll (repeatable)
#   --usergroup TITLE                     put them in this usergroup (repeatable)
#   --new-usergroup TITLE                 make a usergroup they own and belong to (its id is
#                                         "usergroup" in the output); remove takes it away with them
#
# The day's vote and C! top-up is marked done, so balances set here survive signing in.
# Then the member's achievements are checked once, quietly, so the ones their starting
# numbers already earn are settled before the spec starts.
#
use strict;
use warnings;
use lib '/var/everything/ecore', '/var/libraries/lib/perl5';
use Getopt::Long qw(GetOptionsFromArray);
use JSON;
use POSIX qw(strftime);
use Everything;
use Everything::Achievements;

initEverything('everything');

my $PREFIX = 'e2e_tmp_';
my ( $command, @args ) = @ARGV;

if ( ( $command // '' ) eq 'create' ) {
  create(@args);
} elsif ( ( $command // '' ) eq 'remove' ) {
  remove(@args);
} else {
  die "usage: $0 create NAME [options] | remove NAME...\n";
}

sub create {
  my @argv = @_;
  my %o = ( var => [], usergroup => [], follow => [] );
  GetOptionsFromArray( \@argv, \%o, 'xp=i', 'gp=i', 'karma=i', 'level=i', 'var=s@',
    'writeups-this-month=i', 'cools-given=i', 'writeup', 'on-e2node=i', 'reputation=i', 'notify', 'follow=s@', 'usergroup=s@', 'new-usergroup=s' )
    or die "bad options\n";
  my $name = shift @argv;
  die "name must start with $PREFIX\n" unless defined $name && $name =~ /^\Q$PREFIX\E\w+$/;
  die "name must be 20 characters or fewer, or the member can't sign in\n" if length $name > 20;
  die "$name already exists\n" if $DB->getNode( $name, 'user' );

  my $root = $DB->getNode( 'root', 'user' );
  my $id   = $DB->insertNode( $name, 'user', $root, {}, 1 );
  $DB->sqlDelete( 'user', "user_id=$id" );
  my %row = ( user_id => $id, experience => $o{xp} // 0, GP => $o{gp} // 0, karma => $o{karma} // 0, votesleft => 0 );
  @row{qw(passwd salt)} = Everything::Password::create('blah');
  $DB->sqlInsert( 'user', \%row );
  $DB->sqlUpdate( 'node', { author_user => $id }, "node_id=$id" );
  my $user = $DB->getNodeById( $id, 'force' );

  $DB->setNodeParam( $user, 'level_override', $o{level} ) if $o{level};

  my $vars = Everything::Settings->of($user) || {};
  $vars->{votetime} = strftime( '%Y-%m-%d', gmtime );
  for ( @{ $o{var} } ) {
    my ( $k, $v ) = split /=/, $_, 2;
    $vars->{$k} = $v;
  }
  my @follow = ( $o{notify} ? ('achievement') : (), @{ $o{follow} } );
  if (@follow) {
    my %on;
    for my $title (@follow) {
      my $n = $DB->getNode( $title, 'notification' ) or die "no notification '$title'\n";
      $on{ $n->{node_id} } = 1;
    }
    $vars->{settings} = encode_json( { notifications => \%on } );
  }
  Everything::Settings->save( $user, $vars );

  my %out = ( id => $id + 0, name => $name );
  my $thing = $DB->getNode( 'thing', 'writeuptype' );
  my $writeup = sub {
    my ( $e2node, $title ) = @_;
    my $wu = $DB->insertNode( $title, 'writeup', $user,
      { parent_e2node => $e2node, wrtype_writeuptype => $thing->{node_id}, doctext => "<p>$title</p>" }, 1 );
    $DB->sqlUpdate( 'writeup', { publishtime => strftime( '%Y-%m-%d %H:%M:%S', gmtime ) }, "writeup_id=$wu" );
    $DB->insertIntoNodegroup( $DB->getNodeById( $e2node, 'force' ), -1, $wu );
    return $wu;
  };

  if ( my $n = $o{'writeups-this-month'} ) {
    my $e2node = $DB->insertNode( "${name}'s month", 'e2node', $user, {}, 1 );
    $writeup->( $e2node, "${name}'s month ($_)" ) for 1 .. $n;
  }
  if ( $o{writeup} ) {
    if ( my $on = $o{'on-e2node'} ) {
      my $e2node = $DB->getNodeById( $on, 'force' );
      die "--on-e2node $on is not an e2node\n" unless $e2node && $e2node->{type}{title} eq 'e2node';
      $out{e2node}  = $on + 0;
      $out{writeup} = $writeup->( $on, "$e2node->{title} (thing)" ) + 0;
    } else {
      $out{e2node}  = $DB->insertNode( "$name writes", 'e2node', $user, {}, 1 ) + 0;
      $out{writeup} = $writeup->( $out{e2node}, "$name writes (thing)" ) + 0;
    }
    $out{wrtype}  = $thing->{node_id} + 0;
    if ( defined $o{reputation} ) {
      my $wu = $DB->getNodeById( $out{writeup}, 'force' );
      $wu->{reputation} = $o{reputation};
      $DB->updateNode( $wu, -1, undef, 1 );
    }
  }
  if ( my $n = $o{'cools-given'} ) {
    # Ids past any real node, offset by the member's id so two members never share one
    my $base = 2_000_000_000 + ( $id % 100_000 ) * 1000;
    $DB->sqlInsert( 'coolwriteups', { coolwriteups_id => $base + $_, cooledby_user => $id } ) for 1 .. $n;
  }

  if ( my $title = $o{'new-usergroup'} ) {
    die "usergroup '$title' already exists\n" if $DB->getNode( $title, 'usergroup' );
    # Members can't create usergroups, so root makes it and hands it over
    my $gid   = $DB->insertNode( $title, 'usergroup', $root, {}, 1 );
    my $group = $DB->getNodeById( $gid, 'force' );
    $group->{author_user} = $id;
    $DB->updateNode( $group, -1 );
    $DB->insertIntoNodegroup( $DB->getNodeById( $gid, 'force' ), -1, $user );
    $out{usergroup} = $gid + 0;
  }
  for my $title ( @{ $o{usergroup} } ) {
    my $group = $DB->getNode( $title, 'usergroup' ) or die "no usergroup '$title'\n";
    $DB->insertIntoNodegroup( $group, -1, $user );
  }

  Everything::Achievements->check( $id, { notify => 0 } );
  $out{earned} = $DB->{dbh}->selectcol_arrayref(
    'SELECT title FROM achieved JOIN node ON node_id=achieved_achievement WHERE achieved_user=? ORDER BY title',
    {}, $id );
  print encode_json( \%out ), "\n";
  return;
}

sub remove {
  my @names = @_;
  die "name each member to remove\n" unless @names;
  my $dbh = $DB->{dbh};
  for my $name (@names) {
    die "refusing $name: only ${PREFIX}* members are removed\n" unless $name =~ /^\Q$PREFIX\E\w+$/;
    my $user = $DB->getNode( $name, 'user' ) or next;
    my $id   = $user->{node_id};

    my $writeup = $DB->getType('writeup')->{node_id};
    my @mine = @{ $dbh->selectcol_arrayref( 'SELECT node_id FROM node WHERE author_user=? AND node_id<>?', {}, $id, $id ) };
    # Their e2nodes change hands when a writeup is moved off them, so find those by title too
    push @mine, @{ $dbh->selectcol_arrayref( 'SELECT node_id FROM node WHERE title IN (?,?) AND type_nodetype=? AND author_user<>?',
      {}, "$name writes", "${name}'s month", $DB->getType('e2node')->{node_id}, $id ) };
    my @writeups = @{ $dbh->selectcol_arrayref( 'SELECT node_id FROM node WHERE author_user=? AND type_nodetype=?', {}, $id, $writeup ) };
    if (@writeups) {
      my $in = join ',', map { int } @writeups;
      $DB->sqlDelete( 'coolwriteups', "coolwriteups_id IN ($in)" );
      $DB->sqlDelete( 'vote',         "vote_id IN ($in)" );
      $DB->sqlDelete( 'publish',      "publish_id IN ($in)" );
    }
    $DB->sqlDelete( 'publish', "publisher=$id" );
    $DB->sqlDelete( 'softlink_creation', "creater_user_id=$id" );
    # Writeups first, so their e2nodes are empty when they go
    for my $nid ( @writeups, grep { my $n = $_; !grep { $_ == $n } @writeups } @mine ) {
      my $n = $DB->getNodeById( $nid, 'force' ) or next;
      $DB->nukeNode( $n, -1, 1, 1 );
    }

    for my $group ( @{ $dbh->selectcol_arrayref( 'SELECT DISTINCT nodegroup_id FROM nodegroup WHERE node_id=?', {}, $id ) } ) {
      $DB->removeFromNodegroup( $DB->getNodeById( $group, 'force' ), $user, -1 );
    }
    $DB->sqlDelete( 'coolwriteups', "cooledby_user=$id" );
    $DB->sqlDelete( 'vote',         "voter_user=$id" );
    $DB->sqlDelete( 'achieved',     "achieved_user=$id" );
    $DB->sqlDelete( 'notified',     "user_id=$id" );
    $DB->sqlDelete( 'message',      "for_user=$id OR author_user=$id" );
    $DB->sqlDelete( 'message_outbox', "author_user=$id" );
    $DB->sqlDelete( 'suspension',   "suspension_user=$id" );
    $DB->sqlDelete( 'room',         "member_user=$id" );
    $DB->sqlDelete( 'seclog',       "seclog_user=$id" );

    $DB->nukeNode( $DB->getNodeById( $id, 'force' ), -1, 1, 1 );
    $DB->sqlDelete( 'user', "user_id=$id" );
    print "removed $name\n";
  }
  return;
}
