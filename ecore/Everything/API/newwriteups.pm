use Object::Pad;

class Everything::API::newwriteups :isa(Everything::API);

use namespace::autoclean;

sub routes
{
  return {'GET /' => 'get', 'GET /logs' => 'logs'}
}

sub get
{
  my ($self, $REQUEST) = @_;

  return [$self->HTTP_OK, $REQUEST->user->new_writeups];
}

# The New Logs nodelet's list
sub logs
{
  my ($self, $REQUEST) = @_;
  return [$self->HTTP_OK, $REQUEST->user->new_logs];
}

1;
