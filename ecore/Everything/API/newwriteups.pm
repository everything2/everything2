use Object::Pad;

class Everything::API::newwriteups :isa(Everything::API);

use namespace::autoclean;

sub routes
{
  return {"/" => "get", "/logs" => "logs"}
}

sub get
{
  my ($self, $REQUEST) = @_;

  my $writeups_out = $self->APP->filtered_newwriteups($REQUEST->user->NODEDATA);
  unless(UNIVERSAL::isa($writeups_out, "ARRAY"))
  {
    return [$self->HTTP_UNAVAILABLE];
  }
  return [$self->HTTP_OK, $writeups_out];
}

# The New Logs nodelet's list
sub logs
{
  my ($self, $REQUEST) = @_;
  return [$self->HTTP_OK, $self->APP->filtered_newlogs($REQUEST->user->NODEDATA)];
}

1;
