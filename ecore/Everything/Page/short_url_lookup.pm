use Object::Pad;

class Everything::Page::short_url_lookup :isa(Everything::Page);

use namespace::autoclean;
use Everything::Links;

=head1 Everything::Page::short_url_lookup

Short URL redirect handler. Decodes a short URL string and issues a 302 redirect
to the target node. Uses 302 (not 303 or 301) to prevent browser caching.

If the short URL is valid, redirects to the target node.
If invalid, or the node doesn't exist or the viewer can't read it, redirects to the
"nothing found" page.

=cut

# Override display() to always return a redirect response
sub display {
    my ($self, $REQUEST) = @_;

    my $short_string = $REQUEST->param('short_string') // '';
    my $node_id = Everything::Links->from_short($short_string);

    if ($node_id) {
        my $target_node = $self->APP->node_by_id($node_id);

        if ($target_node && $target_node->can_read_node($REQUEST->user)) {
            # Valid short URL - return 302 redirect (not cached by browsers)
            my $redirect_url = $target_node->canonical_url;
            return [$self->HTTP_FOUND, '', {'Location' => $redirect_url}];
        }
    }

    # Invalid, missing or not readable - redirect to nothing found page
    # Use 302 to prevent browser caching in case the node is created later
    my $not_found_node_id = $Everything::CONF->not_found_node;
    my $not_found_node = $self->APP->node_by_id($not_found_node_id);
    my $not_found_url = $not_found_node ? $not_found_node->canonical_url : '/';

    return [$self->HTTP_FOUND, '', {'Location' => $not_found_url}];
}

# buildReactData is no longer called since display() always redirects
sub buildReactData {
    my ($self, $REQUEST) = @_;
    return {};
}


1;
