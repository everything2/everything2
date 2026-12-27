use Object::Pad;

class Everything::Page::other_users_xml_ticker :isa(Everything::Page);

use namespace::autoclean;

sub mimetype { return 'application/xml' }

use Everything::XML;

#TODO: Remove me
use Everything::HTML;

sub display
{
  my ($self, $REQUEST, $node) = @_;

  my @parts;
  my $XG = Everything::XML::generator();
  my $time=180;

  my $curUserID = $REQUEST->user->node_id;
  my $userID;

  my $wherestr = "";

  unless ($REQUEST->user->infravision)
  {
    $wherestr.=' and ' if $wherestr;
    $wherestr.='visible=0';
  }

  my $csr = $self->DB->sqlSelectMany('*', 'room', $wherestr, 'order by experience DESC');
  my @users = ();
  while (my $N = $csr->fetchrow_hashref)
  {
    push @users, $N;
  }

  push @parts, $XG->INFO({site => $self->CONF->site_url, sitename => $self->CONF->site_name,  servertime => scalar(localtime(time))}, 'Rendered by the Other Users XML Ticker');

  my %rooms;
  $rooms{0} = 'outside';
  foreach my $N (@users)
  {
    $userID = $$N{member_user};
    if (not $rooms{$$N{room_id}})
    {
      my $ROOM = $self->APP->node_by_id($N->{room_id});
      next unless $ROOM;
      $rooms{$N->{room_id}} = $ROOM->title;
    }

    push @parts, "\n\t", $XG->user({room =>$rooms{$$N{room_id}}, user_id => $$N{member_user},username=>$$N{nick}},"\n");

  }

  return [$self->HTTP_OK, qq{<?xml version="1.0"?>\n} . $XG->OTHER_USERS(@parts), {"type" => $self->mimetype}];

}

1;
