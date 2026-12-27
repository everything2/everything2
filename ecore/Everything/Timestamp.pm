use Object::Pad;

class Everything::Timestamp;

use Time::Local;
use POSIX;
use namespace::autoclean;

field $timestamp :param :reader;
field $unixtime;

method unixtime { return $unixtime //= $self->_build_unixtime }

sub _build_unixtime
{
  my ($self) = @_;
  if(my ($year, $mon, $day, $hour, $min, $sec) = $self->timestamp =~ /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})/)
  {
    return Time::Local::timegm($sec, $min, $hour, $day, $mon-1, $year-1900);
  }
}

sub compact
{
  my ($self) = @_;
  return POSIX::strftime("%F@%R",gmtime($self->unixtime));
}

1;
