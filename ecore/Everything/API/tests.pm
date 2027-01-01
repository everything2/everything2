use Object::Pad;

class Everything::API::tests :isa(Everything::API);

use namespace::autoclean;

sub MINIMUM_VERSION { return 2 }
sub CURRENT_VERSION { return 3 }

sub routes
{
  return {
  'GET /' => 'get',
  }
}


sub get
{
  my ($self, $REQUEST) = @_;

  my $version = $REQUEST->get_api_version || $self->CURRENT_VERSION;

  if($version == 2)
  {
    return [$self->HTTP_OK, {"v" => $version }];
  }else{
    return [$self->HTTP_OK, {"version" => $version}];
  }
}

1;

