use Object::Pad;

role Everything::Node::helper::s3;

method cdn_link
{
  return $self->APP->asset_uri($self->node_id.".".$self->media_extension);
}

method contentversion
{
  return $self->NODEDATA->{contentversion};
}

1;
