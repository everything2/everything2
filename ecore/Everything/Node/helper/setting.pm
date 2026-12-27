use Object::Pad;

role Everything::Node::helper::setting;

field $vars;
method VARS { return $vars //= $self->_build_VARS }
method clear_VARS { undef $vars; return }

method _build_VARS
{
  return $self->APP->getVars($self->NODEDATA); 
}

method set_vars
{
  my ($new) = @_;
  return Everything::setVars($self->NODEDATA, $new);
}

1;
