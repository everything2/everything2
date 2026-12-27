use Object::Pad;

class Everything::Preference::List :isa(Everything::Preference);

use namespace::autoclean;

field $allowed_values :param :reader;    # a list of them

sub validate
{
  my ($self, $value) = @_;

  return scalar(grep({$value eq "$_"} @{$self->allowed_values}) == 1);
}

sub should_delete
{
  my ($self, $value) = @_;

  return ($value == $self->default_value);
}

1;
