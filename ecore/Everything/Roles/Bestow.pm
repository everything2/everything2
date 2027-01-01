use Object::Pad;

role Everything::Roles::Bestow;

# Shared server-side logic for the "bestow" admin tools (#4497, Refs #4298). Pilot for the
# vertical per-module rationalization: the genuinely server-side work a Page and its API twin
# both need lives here, so the Page stops reaching into storage and the lookup exists once.
#
# Consumers must provide DB() and APP() (Everything::Page and Everything::API both do, via Globals).

# --- websterbless reads ----------------------------------------------------

# The Webster 1913 user node. Shared by the page (for webster_id / the profile link) and the
# API (as the PM sender). getNode is NodeBase-cached, so repeated calls in a request are cheap;
# Webster 1913 is one of the fixture accounts (db/fixtures), so the by-name lookup resolves to a stable node.
method webster_user {
    return $self->DB->getNode('Webster 1913', 'user');
}

# How many messages Webster 1913 has received -- the "N corrections" count the page links to.
method webster_message_count {
    my $webster = $self->webster_user or return 0;
    return $self->DB->sqlSelect('COUNT(*)', 'message', "for_user=$webster->{node_id}") || 0;
}

# What GET /api/websterbless answers: { webster_id, msg_count }, or { error } if the Webster 1913
# account is missing.
method webster_payload {
    my $webster = $self->webster_user
        or return { error => 'Webster 1913 user not found in database.' };
    return {
        webster_id => int($webster->{node_id}),
        msg_count  => int($self->webster_message_count),
    };
}

# What to say about a member whose GP doesn't change, because they've opted out of it
method gp_opted_out {
  my ($target) = @_;
    return "$target->{title} has opted out of the GP system";
}

1;
