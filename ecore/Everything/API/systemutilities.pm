use Object::Pad;

class Everything::API::systemutilities :isa(Everything::API);

use namespace::autoclean;

sub routes
{
  return {'POST /roompurge' => 'roompurge'};
}

sub roompurge
{
  my ($self, $REQUEST) = @_;

  if(!$REQUEST->user->is_admin)
  {
    return [$self->HTTP_FORBIDDEN];
  }
  my $to_delete = $self->DB->sqlSelect("count(*)","room");

  $self->DB->sqlDelete("room","");
  return [$self->HTTP_OK, {purged => $to_delete}];
}

1;
