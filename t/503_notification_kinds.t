#!/usr/bin/perl
use strict;
use warnings;
use utf8;

# Notifications: who may see each kind, sending one to somebody or to everybody who follows it, and dismissing it

use FindBin;
use lib "$FindBin::Bin/lib", '/var/everything/ecore', '/var/libraries/lib/perl5';
use Test::More;
use TestSeed;
use JSON ();
use Everything;
use Everything::Node::notification;

initEverything('everything');
plan skip_all => 'development only' unless $Everything::CONF->is_development;

my $kind   = sub { return $APP->node_by_name($_[0], 'notification') };
my $person = sub { return $APP->node_by_name($_[0], 'user') };
my $follow = sub {    # somebody new, with these turned on
  my ($label, @names) = @_;
  my $row = TestSeed::make_user($DB, $APP, label => $label);
  my $vars = Everything::Settings->of($row);
  $vars->{settings} = JSON::to_json({ notifications => { map { $kind->($_)->node_id => 1 } @names } });
  Everything::Settings->save($row, $vars);
  $DB->updateNode($row, -1);
  return $APP->node_by_id($row->{node_id});
};
my @sent;
my $texts = sub { return [ map { $_->{text} } @{ $_[0]->notifications } ] };
my $last  = sub { push @sent, $DB->sqlSelect('MAX(notified_id)', 'notified', 'user_id = ' . int $_[0]); return $sent[-1] };    # sent to them, or of that kind

subtest 'who may see each kind' => sub {
  my %may = map { my $name = $_; $name => join ' ', grep { $kind->($name)->may_be_seen_by($person->($_)) } qw(normaluser1 genericeditor genericchanop) }
    'voting', 'nodenote', 'newbiewriteup', 'blankedwriteup', 'editor removed writeup', 'draft for review', 'chanop borged user';
  is($may{voting}, 'normaluser1 genericeditor genericchanop', 'everybody: votes');
  is($may{$_}, 'genericeditor', "only an editor: $_") foreach 'nodenote', 'newbiewriteup', 'blankedwriteup', 'editor removed writeup', 'draft for review';
  is($may{'chanop borged user'}, 'genericchanop', 'only a chanop: who was borged');
};

subtest 'sent to one person' => sub {
  my ($them, $other) = map { $follow->($_, 'newdiscussion') } qw(tell_them tell_other);
  my $about = { node_id => $person->('root')->node_id, uid => $person->('root')->node_id, gid => $APP->node_by_name('edev', 'usergroup')->node_id };
  ok($kind->('achievement')->send_to($them->node_id, { achievement_id => 0 }), 'it is sent');
  my $id = $last->($them->node_id);
  is_deeply($texts->($them), ['You earned an [My Achievements|achievement]!'], '... and they are shown it');
  is_deeply($texts->($other), [], '... and nobody else is');

  is($other->dismiss_notification($id), 0, "somebody else can't dismiss it");
  is(scalar @{ $them->notifications }, 1, '... so it is still there');
  is($them->dismiss_notification($id), 1, 'they can');
  is_deeply($texts->($them), [], '... and it goes');
  is($them->dismiss_notification(2_000_000_000), undef, 'there is none with that id');
};

subtest 'sent to everybody who follows the kind' => sub {
  my ($one, $two, $none) = ($follow->('announce_one', 'e2poll'), $follow->('announce_two', 'e2poll'), $follow->('announce_none'));
  my $poll = $DB->sqlSelect('e2poll_id', 'e2poll JOIN node ON node_id = e2poll_id', '1=1', 'ORDER BY e2poll_id LIMIT 1')
    or plan skip_all => 'no polls';
  my $has = sub { my ($user, $id) = @_; return scalar grep { $_->{notified_id} == $id } @{ $user->notifications } };

  ok(Everything::Node::notification->announce('e2poll', { node_id => int $poll }), 'it is sent');
  my $id = $last->($kind->('e2poll')->node_id);
  is($has->($one, $id), 1, 'one follower is shown it');
  is($has->($two, $id), 1, '... and another');
  is($has->($none, $id), 0, '... but not somebody who has it turned off');

  is($none->dismiss_notification($id), 0, "who has it turned off can't dismiss it");
  is($one->dismiss_notification($id), 1, 'a follower dismisses it');
  is($has->($one, $id), 0, '... and it goes for them');
  is($has->($two, $id), 1, '... and not for the other');

  is(Everything::Node::notification->announce('no such kind', {}), 0, 'a kind that is not there is not sent');
};

is($kind->('nodenote')->text({ node_id => 0 }), undef, 'nothing is said about a node that is gone');

$DB->sqlDelete('notified', "notified_id = $_ OR reference_notified_id = $_") foreach @sent;
TestSeed::cleanup($DB);
done_testing;
