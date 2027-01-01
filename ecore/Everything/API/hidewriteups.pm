use Object::Pad;

class Everything::API::hidewriteups :isa(Everything::API);

use namespace::autoclean;
use Everything::Guard;

sub routes
{ 
  return {
  'POST /:id/action/hide' => 'hide_writeup',
  'POST /:id/action/show' => 'show_writeup'
  }
}

sub toggle_writeup
{
  my ($self, $REQUEST, $writeup_id, $notnew) = @_;

  my $writeup = $self->APP->node_by_id($writeup_id);
  if(defined($writeup) and $writeup->type->title eq "writeup")
  {
    $writeup->update($REQUEST->user, {notnew => $notnew});

    $writeup->refresh_new_writeups;

    return [$self->HTTP_OK, {node_id => $writeup->node_id, notnew => ($notnew)?(\1):(\0)}];
  }else{
    $self->devLog("Can't access toggle_writeup due to '$writeup_id' not being a writeup");
    return [$self->HTTP_UNAUTHORIZED];
  }
}

sub hide_writeup
{
  my ($self, $REQUEST, $writeup_id) = @_;
  return $self->toggle_writeup($REQUEST, $writeup_id, 1);
}

sub show_writeup
{
  my ($self, $REQUEST, $writeup_id) = @_;

  return $self->toggle_writeup($REQUEST, $writeup_id, 0); 
}

guard StaffOnly => qw(hide_writeup show_writeup);
1;
