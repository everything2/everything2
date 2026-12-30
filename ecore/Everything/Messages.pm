use Object::Pad;

class Everything::Messages;

use Everything::Markup;
use Everything::Dates;
use Everything::Globals;

=head1 NAME

Everything::Messages - a member's private messages: what they were sent, and what they sent

=head1 SYNOPSIS

  my $mail = Everything::Messages->new(user => $user);
  my $page = $mail->inbox(limit => 25, from => $friend->node_id);
  my $n    = $mail->count('inbox', from => $friend->node_id);

=head1 DESCRIPTION

C<inbox>, C<sent> and C<count> take C<archive> (1 for the archived ones), C<usergroup> (only those to that group),
and C<from> (inbox) or C<to> (sent), an id. The lists also take C<limit> (15, and at most 100) and C<offset>, and are
newest first. The messages come as the pages use them: see C<json>.

Sending one is the sender's: C<send_message> in L<Everything::Node::user>.

A message somebody was sent is a row in C<message>, which also has what's said in the rooms (L<Everything::Chat>).
What they sent is in C<message_outbox>: one row for each time they sent something, however many people it went to.

=cut

field $user :param;

method inbox
{
  my (%want) = @_;
  return [ map { ref($self)->json($_) } @{ $self->_page('message', $self->_inbox_where(%want), %want) } ];
}

method sent
{
  my (%want) = @_;
  my $rows = $self->_page('message_outbox', $self->_sent_where(%want), %want);
  $self->_say_who_to($rows);
  return [ map { ref($self)->json($_) } @$rows ];
}

# How many there are in the inbox, or the outbox
method count
{
  my ($box, %want) = @_;
  my ($table, $where) = $box eq 'outbox' ? ('message_outbox', $self->_sent_where(%want)) : ('message', $self->_inbox_where(%want));
  return int($self->DB->sqlSelect('count(*)', $table, $where) // 0);
}

method _inbox_where
{
  my (%want) = @_;
  my $where = 'for_user=' . int($user->node_id) . ' AND archive=' . int($want{archive} // 0);
  $where .= ' AND for_usergroup=' . int($want{usergroup}) if length($want{usergroup} // '');
  $where .= ' AND author_user=' . int($want{from}) if length($want{from} // '');
  return $where;
}

method _sent_where
{
  my (%want) = @_;
  my $where = 'author_user=' . int($user->node_id) . ' AND archive=' . int($want{archive} // 0);
  my ($to, $usergroup) = map { length($_ // '') && int($_) > 0 ? int($_) : undef } @want{qw(to usergroup)};
  $where .= " AND $_" foreach $self->_sent_to_where($to, $usergroup);
  return $where;
}

# By message_id, which follows the order they came in. The tables update tstamp when a row changes, so by that,
# archived messages would be in the order they were archived (#4005).
method _page
{
  my ($table, $where, %want) = @_;
  my $limit = int($want{limit} // 0) || 15;
  $limit = 15 if $limit < 0;
  $limit = 100 if $limit > 100;
  my $offset = int($want{offset} // 0);
  $offset = 0 if $offset < 0;
  return $self->DB->{dbh}->selectall_arrayref("SELECT * FROM $table WHERE $where ORDER BY message_id DESC LIMIT $limit OFFSET $offset",
    { Slice => {} }) || [];
}

# Which rows of message_outbox were sent to one user, or to one usergroup. They don't store the recipient, and their
# text has come in several forms (#4701):
#   messages API / spam cannon:  you said "..." to [name], [other]   (groups: [name] (usergroup))
#   before 2026:                 you said "..." to <a href="/user/name">name</a> (sent  to 1 noder)
#                                ... <a href="/node/usergroup/name">name</a> (sent  to N noders and 1 group)
#   send_message:                just the message text (only the recipient's copy says who)
# Each form is matched: names in the recipient list after the last '" to ' (with LOCATE, so % and
# _ in names and messages are literal), or for plain text the recipient's own copy. Never by
# timestamp: archiving a Sent row updates its tstamp.
#
# The plain-text match compares MD5s against a DISTINCT derived table, which MySQL builds once.
# A correlated EXISTS comparing the mediumtext per Sent row timed out (25s+) on the busiest
# production Sent list (~21k rows); this form ran in about 0.1s there.
method _sent_to_where
{
  my ($to, $usergroup) = @_;
  my $dbh = $self->DB->{dbh};
  my $author_id = int($user->node_id);

  my $list = q{SUBSTRING_INDEX(message_outbox.msgtext, '" to ', -1)};
  my $said = q{message_outbox.msgtext LIKE 'you said "%'};
  my $has  = sub { return 'LOCATE(' . $dbh->quote($_[0]) . ", $list) > 0" };
  my $link = sub {    # legacy HTML link text, raw or HTML-escaped
    my ($title) = @_;
    my %seen;
    my @forms = grep { !$seen{$_}++ } ($title, Everything::Markup->escape($title));
    return '(' . join(' OR ', map { $has->(">$_</a>") } @forms) . ')';
  };
  my $same_text = sub {    # plain text: the recipient's copy has the same
    my ($who) = @_;
    return 'MD5(message_outbox.msgtext) IN (SELECT t.h FROM (SELECT DISTINCT MD5(m.msgtext) AS h'
      . " FROM message m WHERE m.author_user=$author_id AND $who) AS t)";
  };

  my @clauses;
  if (defined $to) {
    my $them = $self->DB->getNodeById($to) or return '0=1';
    my $name = $them->{title};
    push @clauses, '('
      . "($said AND " . $has->("[$name]") . ' AND NOT ' . $has->("[$name] (usergroup)") . ')'
      . " OR ($said AND " . $link->($name) . ' AND ' . $has->('/user/') . ')'
      . ' OR ' . $same_text->("m.for_user=$to")
      . ')';
  }
  if (defined $usergroup) {
    my $group = $self->DB->getNodeById($usergroup) or return '0=1';
    my $name = $group->{title};
    push @clauses, '('
      . "($said AND " . $has->("[$name] (usergroup)") . ')'
      . " OR ($said AND " . $link->($name) . ' AND ' . $has->('/node/usergroup/') . ')'
      . ' OR ' . $same_text->("m.for_usergroup=$usergroup")
      . ')';
  }
  return @clauses;
}

# Fill in who each of these went to, for "Sent to X" and "Sent to group: Y", from the recipient's copy: the same
# text at the same moment. If they've deleted it, it only says "Sent".
method _say_who_to
{
  my ($rows) = @_;
  return unless @$rows;

  my $dbh = $self->DB->{dbh};
  my $copies = $dbh->selectall_arrayref('SELECT tstamp, msgtext, for_user, for_usergroup FROM message WHERE author_user='
    . int($user->node_id) . ' AND tstamp IN (' . join(',', map { $dbh->quote($_->{tstamp}) } @$rows) . ')', { Slice => {} }) || [];

  # To a usergroup it's a copy for each member, and any of them says which group
  my %copy;
  my $key = sub { return "$_[0]{tstamp}|" . ($_[0]{msgtext} // '') };
  foreach my $row (@$copies) {
    my $have = $copy{ $key->($row) };
    $copy{ $key->($row) } = $row if !$have || ($row->{for_usergroup} && !$have->{for_usergroup});
  }

  foreach my $row (@$rows) {
    my $was = $copy{ $key->($row) } || {};
    $row->{for_usergroup} = $was->{for_usergroup} && $was->{for_usergroup} > 0 ? $was->{for_usergroup} : 0;
    $row->{for_user} = $row->{for_usergroup} ? 0 : $was->{for_user} || 0;
  }
  return;
}

#
# One message, by id: class methods
#

# A row of either table as the pages use it: { message_id, author_user, for_user, for_usergroup (if it was to one),
# msgtext, timestamp, archive }, with the people and the group as { node_id, title, type }
sub json
{
  my ($class, $row) = @_;
  my $APP = $class->APP;
  return {
    message_id  => int($row->{message_id}),
    author_user => $APP->node_json_reference($row->{author_user}),
    for_user    => $APP->node_json_reference($row->{for_user}),
    ($row->{for_usergroup} ? (for_usergroup => $APP->node_json_reference($row->{for_usergroup})) : ()),
    msgtext     => $row->{msgtext},
    timestamp   => Everything::Dates->iso($row->{tstamp}),
    archive     => int($row->{archive}),
  };
}

# The one somebody was sent, if there is one
sub find
{
  my ($class, $id) = @_;
  my $row = $class->DB->sqlSelectHashref('*', 'message', 'message_id=' . int($id));
  return $row && $row->{message_id} ? $class->json($row) : undef;
}

sub set_archived
{
  my ($class, $id, $archived) = @_;
  $class->DB->sqlUpdate('message', { archive => $archived ? 1 : 0 }, 'message_id=' . int($id));
  return $id;
}

sub delete    ## no critic (ProhibitBuiltinHomonyms)
{
  my ($class, $id) = @_;
  $class->DB->sqlDelete('message', 'message_id=' . int($id));
  return $id;
}

1;
