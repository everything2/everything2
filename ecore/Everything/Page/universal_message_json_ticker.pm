use Object::Pad;

class Everything::Page::universal_message_json_ticker :isa(Everything::Page) :does(Everything::MessageTicker);

use namespace::autoclean;

sub mimetype { return 'application/json' }

=head1 NAME

Everything::Page::universal_message_json_ticker - Universal Message JSON Ticker

=head1 DESCRIPTION

A room's messages, or the member's own, in JSON. What can be asked for is in L<Everything::MessageTicker>.

=cut

sub display
{
  my ($self, $REQUEST) = @_;
  return [$self->HTTP_OK, { messages => $self->messages_asked_for($REQUEST) }, { type => $self->mimetype }];
}

1;
