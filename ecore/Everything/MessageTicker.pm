use Object::Pad;

role Everything::MessageTicker;

use Everything::Links;
use Everything::Markup;
use Everything::Settings;

=head1 NAME

Everything::MessageTicker - Role for the pages that give a chat client a room's messages, or its member's own

=head1 DESCRIPTION

Query parameters:

  for_node            the room, or the member themself, or "me" for them (default: 0, which is outside)
  msglimit            only messages with a message_id above this (default: 0)
  backtime            how many minutes back: 5 or 10 for a room (default: 5), any number for private messages (default: all)
  nosort              1 not to put them in order
  links_noparse       1 to leave [links] as they were written
  do_the_right_thing  1 to escape HTML in the room's topic

=head1 METHODS

=head2 messages_asked_for($REQUEST, \&prepared)

  { room => { room_id, content }, topic => { content }, msglist => { msg => [
    { msg_id, msg_time, archive, from => [{ node_id, content }], grp => { type, e2link => { node_id, content } }, txt => { content } } ] } }

The room and topic are there if it's a room they may be in, and its messages if they're in it now. A guest is in every
public room. A room's messages are from the costumes people wear. C<prepared> is done to each text before its links
are made.

=cut

method messages_asked_for {
  my ($REQUEST, $prepared) = @_;
  my $user    = $REQUEST->user;
  my $plain   = ($REQUEST->param('links_noparse') // '') eq '1';
  my $minutes = $REQUEST->int_param('backtime');
  my $id      = ($REQUEST->param('for_node') // '') eq 'me' ? $user->node_id : $REQUEST->int_param('for_node');
  my $node    = $id ? $self->APP->node_by_id($id) : Everything::Node::room->new({ node_id => 0, title => 'outside' });

  my %answer = (msglist => { msg => [] });
  my ($where, @with);
  if ($node && $node->isa('Everything::Node::room'))
  {
    return \%answer unless $node->admits($user) && (!$user->is_guest || Everything::Settings->named('public rooms')->{$id});

    my $topic = Everything::Settings->named('Room Topics')->{$id} // '';
    $topic = Everything::Markup->escape_outside_links($topic) if !$plain && $REQUEST->param('do_the_right_thing');
    $answer{room}  = { room_id => "$id", content => $node->title };
    $answer{topic} = { content => $plain ? $topic : Everything::Links->in_text($topic) };

    return \%answer unless $user->is_guest || ($user->in_room // 0) == $id;
    ($where, @with) = ('room = ? AND for_user = 0', $id);
    $minutes = 5 unless $minutes == 10;
  }
  elsif ($id && $id == $user->node_id && !$user->is_guest)
  {
    ($where, @with) = ('for_user = ? AND room = 0', $id);
  }
  else
  {
    return \%answer;
  }

  $where .= ' AND message_id > ?';
  push @with, $REQUEST->int_param('msglimit');
  if ($minutes > 0)
  {
    $where .= ' AND tstamp >= DATE_SUB(NOW(), INTERVAL ? MINUTE)';
    push @with, $minutes;
  }
  # The index saves it from reading the whole table
  my $rows = $self->DB->sqlSelectMany('*', 'message USE INDEX (foruser_tstamp)', $where,
    ($REQUEST->param('nosort') // '') eq '1' ? '' : 'ORDER BY message_id', \@with);
  while (my $row = $rows->fetchrow_hashref)
  {
    push @{$answer{msglist}{msg}}, $self->_as_message($row, $answer{room}, $plain, $prepared);
  }
  return \%answer;
}

method _as_message {
  my ($row, $in_room, $plain, $prepared) = @_;
  my $text = $prepared ? $prepared->($row->{msgtext}) : $row->{msgtext};
  my %message = (msg_id => $row->{message_id}, msg_time => $row->{tstamp}, $row->{archive} ? (archive => 1) : (),
    txt => { content => $plain ? $text : Everything::Links->in_text($text) });

  if (my $from = $self->APP->node_by_id($row->{author_user}))    # their account may be gone
  {
    my $costume = $in_room ? $from->costume : '';
    $message{from} = [ { node_id => $from->node_id, content => length $costume ? $costume : $from->title } ];
  }
  if (my $group = $row->{for_usergroup} && $self->APP->node_by_id($row->{for_usergroup}))
  {
    $message{grp} = { type => $group->type->title, e2link => { node_id => $group->node_id, content => $group->title } };
  }
  return \%message;
}

1;
