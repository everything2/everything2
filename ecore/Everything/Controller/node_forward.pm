use Object::Pad;

class Everything::Controller::node_forward :isa(Everything::Controller);

use namespace::autoclean;
use Everything::Links;

# Controller for node_forward nodes
# Handles HTTP redirects properly (headers before body)
# Migrated from Everything::Delegation::htmlpage

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $APP = $self->APP;
    my $CONF = $self->CONF;
    my $query = $REQUEST->cgi;

    my $origTitle = $query->param("originalTitle") // '';
    my $circularLink = ($origTitle eq $node->title);

    my $target    = $APP->node_by_id($node->NODEDATA->{doctext} || 0);
    my $bad_link  = $circularLink || !$target;
    my $came_from = $query->param('lastnode_id');
    $origTitle ||= $node->title;

    my $redirect_url;
    if ($bad_link && $REQUEST->user->is_admin) {
        # An admin can mend it
        $redirect_url = Everything::Links->with_query($node->path, { displaytype => 'edit', circularLink => $circularLink });
    } else {
        # Where it goes, or, when that's nowhere or itself, to what search finds by its name
        my %params = $bad_link ? (match_all => 1) : (originalTitle => $origTitle);
        $params{lastnode_id} = $came_from if $came_from;
        my $path = $bad_link ? Everything::Links->path(type => 'e2node', title => $node->title) : $target->path;
        $redirect_url = Everything::Links->with_query($path, \%params);
    }

    # Build full URL for Location header
    my $protocol = ($CONF->environment eq "development") ? 'http://' : 'https://';
    my $full_url = $protocol . $ENV{HTTP_HOST} . $redirect_url;

    # Return proper HTTP 303 redirect
    # Controllers return [status, body, headers] - headers are sent BEFORE body
    return [$self->HTTP_SEE_OTHER, '', { 'Location' => $full_url }];
}

1;
