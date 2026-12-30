package Everything::Achievements;

use strict;
use warnings;
use Everything::Globals;
use Everything::Settings;

#############################################################################
#
# Everything::Achievements
#
# What each achievement takes, and the check that awards it.
#
# An achievement node holds what members see: its title, display text, type
# (which events re-check it), subtype (used for display order) and whether
# it can still be earned. This module holds the rules. Each node title
# maps to a count about the member and a threshold, or to a small check of
# its own. t/020_achievements.t checks that every achievement node has a
# rule here and every rule has a node.
#
# Everything::Achievements->check($user_id, @types). With no types, every
# achievement is checked. Each count is worked out once per check and only
# for achievements the member doesn't have yet.
#
#############################################################################

# A count about the member, given ($APP, $user_id).
my %COUNTS = (
  writeups => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'COUNT(*)', 'node', 'author_user=? AND type_nodetype=?', [ $uid, _writeup_type($APP) ] );
  },
  cools_given => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'COUNT(*)', 'coolwriteups', 'cooledby_user=?', [$uid] );
  },
  cools_received => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'COUNT(*)', 'coolwriteups JOIN node ON coolwriteups_id=node_id',
      'author_user=? AND type_nodetype=?', [ $uid, _writeup_type($APP) ] );
  },
  most_cools_on_a_writeup => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'MAX(writeup.cooled)', 'writeup JOIN node ON node_id=writeup_id',
      'author_user=? AND type_nodetype=?', [ $uid, _writeup_type($APP) ] );
  },
  best_reputation => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'MAX(reputation)', 'node', 'author_user=? AND type_nodetype=?', [ $uid, _writeup_type($APP) ] );
  },
  worst_reputation => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'MIN(reputation)', 'node', 'author_user=? AND type_nodetype=?', [ $uid, _writeup_type($APP) ] );
  },
  total_reputation => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'SUM(reputation)', 'node', 'author_user=? AND type_nodetype=?', [ $uid, _writeup_type($APP) ] );
  },
  # Writeups with a middling reputation despite at least 30 votes
  divisive_writeups => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'COUNT(*)',
      '(SELECT node_id FROM node JOIN vote ON vote_id=node_id'
        . ' WHERE author_user=? AND type_nodetype=? AND reputation BETWEEN -5 AND 10'
        . ' GROUP BY node_id HAVING COUNT(*) >= 30) AS divisive',
      '', [ $uid, _writeup_type($APP) ] );
  },
  votes_cast => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'COUNT(*)', 'vote', 'voter_user=?', [$uid] );
  },
  experience => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'experience', 'user', 'user_id=?', [$uid] );
  },
  karma => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'karma', 'user', 'user_id=?', [$uid] );
  },
  # Most writeups published in one calendar month
  best_month => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'MAX(n)',
      '(SELECT COUNT(*) AS n FROM node JOIN writeup ON node_id=writeup_id'
        . ' WHERE author_user=? AND type_nodetype=?'
        . ' GROUP BY YEAR(publishtime), MONTH(publishtime)) AS months',
      '', [ $uid, _writeup_type($APP) ] );
  },
  defenestrations => sub {
    my ( $APP, $uid ) = @_;
    return _select( $APP, 'COUNT(*)', 'document JOIN node ON document_id=node_id',
      "author_user=? AND type_nodetype=? AND UPPER(doctext) LIKE '%DEFENESTRATE%'", [ $uid, _writeup_type($APP) ] );
  },
  eggs_bought   => sub { return _var( @_, 'easter_eggs_bought' ) },
  tokens_bought => sub { return _var( @_, 'tokens_bought' ) },
  wheel_spins   => sub { return _var( @_, 'spin_wheel' ) },
);

# Achievement node title => rule. A rule is one of:
#   { count => NAME, at_least => N }   the count is N or more
#   { count => NAME, at_most  => N }   the count is N or less
#   { check => sub { ($user) } }        anything else, asked of the user object
#   { never => 1 }                      can't be earned (retired)
my %RULES = (
  cooled050  => { count => 'cools_given', at_least => 50 },
  cooled100  => { count => 'cools_given', at_least => 100 },
  coolnode05 => { count => 'most_cools_on_a_writeup', at_least => 5 },
  coolnode10 => { count => 'most_cools_on_a_writeup', at_least => 10 },
  coolnode20 => { count => 'most_cools_on_a_writeup', at_least => 20 },
  cools050   => { count => 'cools_received', at_least => 50 },
  cools100   => { count => 'cools_received', at_least => 100 },
  cools200   => { count => 'cools_received', at_least => 200 },
  cools500   => { count => 'cools_received', at_least => 500 },

  'experience-1'  => { count => 'experience', at_most  => -1 },
  experience01000 => { count => 'experience', at_least => 1000 },
  experience10000 => { count => 'experience', at_least => 10000 },
  experience50000 => { count => 'experience', at_least => 50000 },

  "Fool's Errand" => { never => 1 },

  karma20 => { count => 'karma', at_least => 20 },

  eggs100       => { count => 'eggs_bought',   at_least => 100 },
  tokens100     => { count => 'tokens_bought', at_least => 100 },
  wheelspin1000 => { count => 'wheel_spins',   at_least => 1000 },

  'reputation-10'      => { count => 'worst_reputation',  at_most  => -10 },
  reputation050        => { count => 'best_reputation',   at_least => 50 },
  reputation100        => { count => 'best_reputation',   at_least => 100 },
  reputation200        => { count => 'best_reputation',   at_least => 200 },
  reputationMix        => { count => 'divisive_writeups', at_least => 1 },
  totalreputation01000 => { count => 'total_reputation',  at_least => 1000 },
  totalreputation05000 => { count => 'total_reputation',  at_least => 5000 },
  totalreputation10000 => { count => 'total_reputation',  at_least => 10000 },

  userNate => { check => sub { return $_[0]->node_id == 220 } },

  usergroupBritnoders => { check => sub { return $_[0]->in_group('britnoders') } },
  usergroupEdev       => { check => sub { return $_[0]->is_developer } },
  usergroupGods       => { check => sub { return $_[0]->is_admin } },
  usergroupNinjagirls => { check => sub { return $_[0]->in_group('ninjagirls') } },
  usergroupValhalla   => { check => sub { return $_[0]->in_group('valhalla') } },

  votes01000 => { count => 'votes_cast', at_least => 1000 },
  votes05000 => { count => 'votes_cast', at_least => 5000 },
  votes10000 => { count => 'votes_cast', at_least => 10000 },
  votes50000 => { count => 'votes_cast', at_least => 50000 },

  openwindow        => { count => 'defenestrations', at_least => 15 },
  writeups0100      => { count => 'writeups',   at_least => 100 },
  writeups0500      => { count => 'writeups',   at_least => 500 },
  writeups1000      => { count => 'writeups',   at_least => 1000 },
  writeupsMonth10   => { count => 'best_month', at_least => 10 },
  writeupsMonth20   => { count => 'best_month', at_least => 20 },
  writeupsMonth30   => { count => 'best_month', at_least => 30 },
  writeupsMonthMost => { never => 1 },
  writeupsNuked100  => { never => 1 },   # counted the retired heaven table (#4204)
);

sub rules  { return \%RULES }
sub counts { return \%COUNTS }

# An achievement's name as plain text, from its display: the bold part if there is one
# ("<strong>Are You Experienced?</strong><br /><i>1000 XP</i>"), with markup and link
# brackets removed.
sub name {
  my ( $class, $display ) = @_;
  $display //= '';
  my $name = $display =~ m{<(strong|b)>(.*?)</\1>}is ? $2 : $display;
  $name =~ s/<[^>]*>/ /g;
  $name =~ s/\[[^\[\]|]*\|([^\[\]]*)\]/$1/g;        # [target|shown]
  $name =~ s/\[([^\[\]]*)\[[^\[\]]*\]\]/$1/g;       # [title[type]]
  $name =~ s/\[([^\[\]]*)\]/$1/g;                   # [title]
  $name =~ s/\s+/ /g;
  $name =~ s/^\s+|\s+$//g;
  return $name;
}

# A short description of what earns an achievement, for its node page.
sub describe {
  my ( $class, $title ) = @_;
  my $rule = $RULES{ $title // '' } or return 'No rule: it can\'t be earned';
  return 'Retired: it can\'t be earned' if $rule->{never};
  return 'A check of its own (see %RULES)' if $rule->{check};
  ( my $count = $rule->{count} ) =~ tr/_/ /;
  return "$count of at least $rule->{at_least}" if defined $rule->{at_least};
  return "$count of at most $rule->{at_most}";
}

# A member's achievements for My Achievements: what they've earned (including retired
# ones they got while they could), and what they can still earn. Reads only.
sub list {
  my ( $class, $APP, $user_id ) = @_;
  my $csr = $APP->{db}->sqlSelectMany(
    # MAX() folds duplicate earned rows into one
    'achievement_id, display, achievement_still_available, achievement_type, subtype,'
      . ' MAX(achieved_achievement) AS achieved_achievement',
    'achievement LEFT OUTER JOIN achieved ON achieved_achievement=achievement_id AND achieved_user=?',
    '', 'GROUP BY achievement_id ORDER BY achievement_type, subtype DESC, achievement_id', [$user_id] );

  my ( @achieved, @unachieved );
  while ( my $row = $csr->fetchrow_hashref ) {
    my $achievement = {
      id      => int( $row->{achievement_id} ),
      display => $row->{display},
      type    => $row->{achievement_type},
      subtype => $row->{subtype},
    };
    if    ( $row->{achieved_achievement} )        { push @achieved,   $achievement }
    elsif ( $row->{achievement_still_available} ) { push @unachieved, $achievement }
  }
  $csr->finish;

  return {
    achieved       => \@achieved,
    unachieved     => \@unachieved,
    achieved_count => scalar @achieved,
    total_count    => @achieved + @unachieved,
  };
}

# Check a member's achievements and award any they now qualify for: check($user_id), or of some types only:
# check($user_id, 'vote', 'cool'). The types are vote, cool, reputation, experience, writeup, karma, usergroup,
# miscellaneous and user. The last argument can be a hash:
#   notify => 0        don't send the "you earned" notification
#   dry_run => 1       award nothing; return what would be awarded
# Returns the node_ids newly awarded.
sub check {
  my ( $class, $user_id, @types ) = @_;
  my %opts = @types && ref $types[-1] ? %{ pop @types } : ();
  my ( $APP, $DB ) = ( $class->APP, $class->DB );

  return [] unless defined $user_id && $user_id =~ /^\d+$/;
  my $user = $DB->getNodeById($user_id);
  return [] unless $user && $user->{type}{title} eq 'user';
  my $member = $APP->get_blessed_node($user);
  return [] if $member->is_guest;

  my %want = map { $_ => 1 } @types;
  my @achievements = grep {
    $_->{achievement_still_available} && ( !%want || $want{ $_->{achievement_type} // '' } )
  } $DB->getNodeWhere( {}, 'achievement', 'title' );
  return [] unless @achievements;

  my %have = map { $_ => 1 } @{
    $DB->{dbh}->selectcol_arrayref(
      'SELECT achieved_achievement FROM achieved WHERE achieved_user=?', {}, $user_id ) || []
  };

  my ( %count, @awarded );
  foreach my $achievement (@achievements) {
    next if $have{ $achievement->{node_id} };
    my $rule = $RULES{ $achievement->{title} } or next;
    next unless _passes( $APP, $member, $rule, \%count );

    if ( $opts{dry_run} ) {
      push @awarded, $achievement->{node_id};
      next;
    }

    # The unique key on (achieved_user, achieved_achievement) means two checks at once
    # award only one row; only the one that added it sends the notification. The database
    # fills in achieved_time (UTC); rows from before it was added have none.
    my $added = $DB->{dbh}->do(
      'INSERT IGNORE INTO achieved (achieved_user, achieved_achievement) VALUES (?, ?)',
      {}, $user_id, $achievement->{node_id} );
    next unless $added && $added > 0;

    push @awarded, $achievement->{node_id};
    _notify( $APP, $user, $achievement ) unless defined $opts{notify} && !$opts{notify};
  }

  return \@awarded;
}

sub _passes {
  my ( $APP, $member, $rule, $count ) = @_;
  return 0 if $rule->{never};
  return $rule->{check}->($member) ? 1 : 0 if $rule->{check};

  my $name = $rule->{count};
  $count->{$name} = ( $COUNTS{$name}->( $APP, $member->node_id ) // 0 ) unless exists $count->{$name};
  my $value = $count->{$name};
  return $value >= $rule->{at_least} ? 1 : 0 if defined $rule->{at_least};
  return $value <= $rule->{at_most}  ? 1 : 0 if defined $rule->{at_most};
  return 0;
}

sub _notify {
  my ( $APP, $user, $achievement ) = @_;
  my $notification = $APP->node_by_name( 'achievement', 'notification' ) or return;
  return unless $APP->_user($user)->wants_notification( $notification->node_id );
  $notification->send_to( $user->{node_id}, { achievement_id => $achievement->{node_id} } );
  return;
}

sub _select {
  my ( $APP, $what, $from, $where, $bind ) = @_;
  return $APP->{db}->sqlSelect( $what, $from, $where, '', $bind );
}

sub _writeup_type {
  my ($APP) = @_;
  return $APP->{db}->getType('writeup')->{node_id};
}

# A number kept in the member's settings, read from the database so a
# purchase earlier in the same request is counted.
sub _var {
  my ( $APP, $uid, $key ) = @_;
  my $vars = $APP->{db}->sqlSelect( 'vars', 'setting', 'setting_id=?', '', [$uid] ) // '';
  my $value = Everything::Settings->from_text($vars)->{$key} // 0;
  return $value =~ /^\s*(-?\d+)/ ? $1 : 0;
}

1;
