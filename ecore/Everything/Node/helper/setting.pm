use Object::Pad;

role Everything::Node::helper::setting;

use Everything::Settings;

field $vars;
method VARS { return $vars //= $self->_build_VARS }
method clear_VARS { undef $vars; return }

method _build_VARS
{
  return Everything::Settings->of($self->NODEDATA); 
}

method set_vars
{
  my ($new) = @_;
  return Everything::Settings->save($self->NODEDATA, $new);
}

1;
