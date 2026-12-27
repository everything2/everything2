use Object::Pad;

class Everything::Preference::String :isa(Everything::Preference);

use namespace::autoclean;

field $allowed_values :param :reader;    # a pattern they match

sub validate
{
  my ($self, $value) = @_;

  return scalar($value =~ $self->allowed_values);
}

sub should_delete
{
  my ($self, $value) = @_;

  return ($value eq "" or $value =~ /^\s+$/);
}

1;
