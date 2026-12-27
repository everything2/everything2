use Object::Pad;

class Everything::Page::_unimplemented :isa(Everything::Page);

use namespace::autoclean;

# Fallback page for nodetypes/documents that don't have a dedicated Page class.
# This renders a friendly error message directing users to report the issue.

sub buildReactData {
    my ($self, $REQUEST) = @_;

    my $node = $REQUEST->node;

    return {
        type => 'unimplemented_page',
        node => {
            node_id => $node->node_id,
            title => $node->title,
            nodeType => $node->type->title,
        },
        page => {
            node_id => $node->node_id,
            title => $node->title,
        },
    };
}

1;
