use Object::Pad;

class Everything::Page::universal_message_xml_ticker :isa(Everything::Page) :does(Everything::XMLTicker) :does(Everything::MessageTicker);

use namespace::autoclean;
use Everything::Markup;

sub mimetype { return 'application/xml' }

=head1 NAME

Everything::Page::universal_message_xml_ticker - Universal Message XML Ticker

=head1 DESCRIPTION

A room's messages, or the member's own, in XML. What can be asked for is in L<Everything::MessageTicker>.

=cut

sub generate_xml
{
  my ($self, $REQUEST) = @_;
  my $XG       = $self->xml_generator;
  my $messages = $self->messages_asked_for($REQUEST, sub { return Everything::Markup->escape($_[0]) });
  my $e2link   = sub { my ($to) = @_; return $XG->e2link({ map { $_ => $to->{$_} } grep { $_ ne 'content' } keys %$to }, $to->{content}) };

  my @list;
  foreach my $message (@{$messages->{msglist}{msg}})
  {
    my @parts;
    foreach my $from (@{$message->{from} || []})
    {
      my $md5 = $self->APP->node_by_id($from->{node_id})->gravatar_md5;
      push @parts, $XG->from($e2link->({ %$from, md5 => $md5 })), "\n";
    }
    push @parts, $XG->grp({ type => $message->{grp}{type} }, $e2link->($message->{grp}{e2link})), "\n" if $message->{grp};
    push @list, $XG->msg({ map { $_ => $message->{$_} } grep { exists $message->{$_} } qw(msg_id msg_time archive) },
      "\n", @parts, $XG->txt($message->{txt}{content}), "\n"), "\n";
  }

  my @room = $messages->{room}
    ? ($XG->room({ room_id => $messages->{room}{room_id} }, $messages->{room}{content}), "\n", $XG->topic($messages->{topic}{content}), "\n") : ();
  return $self->xml_header . $XG->messages("\n", $XG->msglist("\n", @list), "\n", @room);
}

1;
