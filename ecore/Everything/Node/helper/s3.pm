use Object::Pad;

role Everything::Node::helper::s3;

use Everything::Assets;

method cdn_link
{
  return Everything::Assets->url($self->node_id.".".$self->media_extension);
}

1;
