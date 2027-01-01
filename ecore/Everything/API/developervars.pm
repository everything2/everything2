use Object::Pad;

class Everything::API::developervars :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;

sub routes
{ 
  return {
  'GET /' => 'get_vars',
  }
}

sub get_vars
{
  my ($self, $REQUEST) = @_;

  my $output = {};

  foreach my $key (keys %{$REQUEST->user->VARS})
  {
    $output->{$key} = $REQUEST->user->VARS->{$key};
  }

  return [$self->HTTP_OK, $output];
}

guard DeveloperOnly => qw(get_vars);
1;
