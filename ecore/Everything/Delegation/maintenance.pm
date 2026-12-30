package Everything::Delegation::maintenance;

use strict;
use warnings;

# Work done on every save or delete of an e2node, writeup, draft or node forward, from
# NodeBase::nodeMaintenance, which calls <type>_<create|update|delete>($DB, $USER, $APP, $node).
# What a type needs only when it's made or deleted is in its class (Everything::Node::*):
# "created" and "delete".

BEGIN {
  *getNode = *Everything::HTML::getNode;
  *getNodeById = *Everything::HTML::getNodeById;
  *getId = *Everything::HTML::getId;
}

sub e2node_create
{
  my ($DB, $USER, $APP, $E2NODE) = @_;
  $DB->getRef($E2NODE);

  $$E2NODE{createdby_user} = $$E2NODE{author_user} || $DB->getId($USER);
  $$E2NODE{author_user} = $DB->getId($DB->getNode('Content Editors', 'usergroup')); # Content Editors can update it; author can't

  $DB->updateNode($E2NODE, -1);
  return;
}

sub e2node_update
{
  my ($DB, $USER, $APP, $E2NODE) = @_;
  $DB->getRef($E2NODE);

  my $CE = $DB->getId($DB->getNode('Content Editors', 'usergroup'));

  if ($$E2NODE{author_user} != $CE) {
    $$E2NODE{createdby_user} = $$E2NODE{author_user};
    $$E2NODE{author_user} = $CE; # Content Editors can update node, creator cannot
    $DB->updateNode($E2NODE, -1);
  }

  $APP->get_blessed_node($E2NODE)->repair('keep the order');

  return;
}

sub writeup_update
{
  my ($DB, $USER, $APP, $WRITEUP) = @_;
  $DB->getRef($WRITEUP);
  return unless $WRITEUP;
  my $E2NODE = $DB->getNodeById($$WRITEUP{parent_e2node});

  return unless $E2NODE;

  # avoid duplicate draft/writeup titles
  foreach ($DB->getNodeWhere({ # should be at most one, but if not, we fix that, too:
    title => $$E2NODE{title}, author_user => $$WRITEUP{author_user}}, 'draft')){
      $DB->updateNode($_, -1);
  }

  $DB->{cache}->incrementGlobalVersion($E2NODE);

  return;
}

sub e2node_delete
{
  my ($DB, $USER, $APP, $N) = @_;

  $DB->getRef($N);
  my $group = $$N{group};

  return unless $group;

  my $user = $APP->get_blessed_node($USER) or return;
  foreach my $id (@$group) {
    my $writeup = $APP->node_by_id(getId($id)) or next;
    $writeup->unpublish($user, 'parent node deleted') if $writeup->type->title eq 'writeup';
  }
  return;
}

sub writeup_delete
{
  my ($DB, $USER, $APP, $WRITEUP) = @_;

  # Writeups shouldn't be nuked, but gods can. It's turned into a draft first; then the draft
  # gets nuked.
  my $user = $APP->get_blessed_node($USER) or return;
  $APP->get_blessed_node($WRITEUP)->unpublish($user, '(nuked)');

  return;
}

sub draft_create
{
  my ($DB, $USER, $APP, $D) = @_;
  $DB->getRef($D);

  $$D{publication_status} ||= $DB->getNode('private', 'publication_status')->{node_id};

  $DB->updateNode($D, $USER);
  return;
}

sub draft_update
{
  my ($DB, $USER, $APP, $N) = @_;
  $DB->getRef($N);

  # The ids this hook puts into SQL come from the in-memory node being saved: numbers only.
  my $as_number = sub { my ($v) = @_; return (defined $v && !ref $v && "$v" =~ /\A\d+\z/) ? int($v) : 0 };
  my ($author_id, $type_id, $node_id) = map { $as_number->($$N{$_}) } qw(author_user type_nodetype node_id);

  # avoid empty names/duplicate names for writeups/drafts by same user:
  my $title = my $urTitle = Everything::Node->clean_title($$N{title}) || 'untitled draft';
  my $count = 1;

  while(
    $DB->sqlSelect(
      'node_id',
      'node',
      'title='.$DB->quote($title)
      ."AND type_nodetype=$type_id AND author_user=$author_id AND node_id!=$node_id") or
    $DB->sqlSelect(
      'writeup_id',
      'node e2 JOIN writeup ON e2.node_id=parent_e2node JOIN node wu ON wu.node_id=writeup_id',
      'e2.title='.$DB->quote($title)."AND wu.author_user=$author_id")
  ){
    $title = "$urTitle ($count)";
    $count++;
  }

  return if $title eq $$N{title};

  $$N{title} = $title;
  $DB->updateNode($N, $USER);
  return;
}

sub draft_delete
{
  my ($DB, $USER, $APP, $id) = @_;

  # get rid of any votes and cools left over from a time as a writeup
  # record level-relevant info for old users who have not recalculated their XP

  my $N = getNodeById($id);
  my @cache = (); @cache = $DB->sqlSelect('upvotes, cools',
    'xpHistoryCache', # xpHistoryCache for user is deleted once XP has been recalculated
    "xpHistoryCache_id=$$N{author_user}") if $$N{author_user} < 1960662; # magic number identifies October 29, 2008

  my $totalvotes = int($DB -> sqlDelete('vote', "vote_id=$N->{node_id}"));
  my $cools = int($DB -> sqlDelete('coolwriteups', "coolwriteups_id=$N->{node_id}"));

  return unless @cache;

  my $upvotes = ($totalvotes + $$N{reputation})/2;
  # ... if the voting history was lost in Node Heaven, improvise:
  $upvotes = $$N{reputation} if $totalvotes < $$N{reputation} || $upvotes != int($upvotes);

  return unless $upvotes || $cools;

  $upvotes += $cache[0];
  $cools += $cache[1];

  $DB->sqlUpdate('xpHistoryCache', {upvotes => $upvotes, cools => $cools}, "xpHistoryCache_id=$$N{author_user}");
  return;
}

sub node_forward_update
{
  my ($DB, $USER, $APP, $FORWARD) = @_;
  $DB->getRef($FORWARD);

  # A target typed as a title is stored as the e2node's id
  my $target = $$FORWARD{doctext} // '';
  return unless $target =~ /\D/;

  my $forwardId = getId(getNode($target, "e2node"));
  return unless $forwardId && $forwardId ne $target; # no infinite recursion, please, we're British.

  $$FORWARD{doctext} = $forwardId;
  $DB->updateNode($FORWARD, -1);
  return;
}

1;
