package Everything::API::customstyle;

use Moose;
extends 'Everything::API';

=head1 Everything::API::customstyle

The viewer's custom stylesheet override (C<$VARS-E<gt>{customstyle}>).

C<GET /api/customstyle> is what the Style Defacer edits (it saves through C</api/preferences/set>).

C<POST /api/customstyle/clear> deletes it. This replaces the legacy C<?clearVandalism>
GET that mutated VARS as a side effect inside the_catwalk / theme_nirvana's
C<buildReactData>, so those page controllers can be pure-render resolvers
(roadmap step 2 — every mutating page action becomes a React-driven API call).

C<GET /api/customstyle/popular> is the stylesheets members use, for Theme Nirvana. Public.

=cut

sub routes {
    return {
        '/' => 'show',
        'clear' => 'clear_customstyle',
        'popular' => 'popular',
    };
}

# GET /api/customstyle -- the viewer's custom styles.
sub show {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    return [$self->HTTP_OK, { success => 1, customstyle => $user->VARS->{customstyle} || '' }];
}

# POST /api/customstyle/clear -- drop the viewer's custom stylesheet override.
sub clear_customstyle {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Login required'}]
        if $user->is_guest;

    return [$self->HTTP_OK, {success => 0, error => 'POST only'}]
        unless uc($REQUEST->request_method // '') eq 'POST';

    my $VARS = $user->VARS;
    delete $VARS->{customstyle};
    $user->set_vars($VARS);

    return [$self->HTTP_OK, {
        success => 1,
        message => 'Your custom theme has been cleared.',
    }];
}

# GET /api/customstyle/popular -- the default stylesheet, then the ones that members seen in the last
# six months chose, most used first; and the viewer's own choice.
sub popular {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $VARS = $REQUEST->user->VARS;

    my $default    = $DB->getNode($self->CONF->default_style, 'stylesheet');
    my $default_id = $default ? int($default->{node_id}) : 0;

    my $chosen = $DB->{dbh}->selectcol_arrayref(q{
        SELECT setting.vars FROM setting JOIN user ON setting.setting_id = user.user_id
        WHERE user.lasttime >= NOW() - INTERVAL 6 MONTH AND setting.vars LIKE '%userstyle=%'});
    my %users;
    for my $vars (@$chosen) {
        $users{ int $1 }++ if $vars =~ /(?:\A|&)userstyle=([0-9]+)/;
    }
    delete $users{$default_id};

    my @stylesheets;
    for my $style_id ($default_id, sort { $users{$b} <=> $users{$a} || $a <=> $b } keys %users) {
        my $style  = $DB->getNodeById($style_id) or next;
        my $author = $DB->getNodeById($style->{author_user});
        push @stylesheets, {
            node_id => int($style->{node_id}),
            title   => $style->{title},
            author  => $author ? { node_id => int($author->{node_id}), title => $author->{title} } : undef,
            ($style_id == $default_id ? (is_default => 1) : (user_count => $users{$style_id})),
        };
    }

    my $current = $VARS->{userstyle} ? $DB->getNodeById($VARS->{userstyle}) : undef;
    return [$self->HTTP_OK, {
        success          => 1,
        stylesheets      => \@stylesheets,
        current_style    => $current ? { node_id => int($current->{node_id}), title => $current->{title} } : undef,
        has_custom_style => length($VARS->{customstyle} // '') ? \1 : \0,
    }];
}

__PACKAGE__->meta->make_immutable;

1;
