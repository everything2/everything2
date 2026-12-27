package Everything::API::settings;

use Moose;
use namespace::autoclean;

use JSON;
use Everything::Constants;
use Everything::Node::stylesheet;

extends 'Everything::API';

=head1 NAME

Everything::API::settings - everything the Settings page shows

=head1 DESCRIPTION

  GET /api/settings

Members only: the viewer's own preferences, nodelets, notifications, blocked and favourite users,
bookmarks and profile, and what they can choose from. Editors get the Admin tab's settings too. Each
part is saved through its own API (preferences, nodelets, user/edit, ...).

=cut

# Preferences that are numbers, by the tab they're on
my @DISPLAY = qw(
    nogradlinks noquickvote fxDuration noreplacevotebuttons votesafety coolsafety
    HideWriteupOnE2node textareaSize
    nohints nohintSpelling nohintHTML hintXHTML hintSilly
    anonymousvote informmsgignore
);
my @ADVANCED = qw(
    info_authorsince_off hidemsgme hidemsgyou hidevotedata hidehomenodeUG hidehomenodeUC
    showrecentwucount hidelastnoded hideauthore2node noSoftLinks nosocialbookmarking
    no_notify_kill no_editnotification no_coolnotification no_likeitnotification
    no_bookmarknotification no_bookmarkinformer anonymous_bookmark no_discussionreplynotify hidelastseen
    sortmyinbox getofflinemsgs
    noTypoCheck hidenodeshells GPoptout defaultpostwriteup nonodeletcollapser HideNewWriteups nullvote
);

# These only do anything for editors and admins. Other members aren't offered them, but one already
# in their saved list stays there (#4861).
my %STAFF_NODELETS = map { $_ => 1 } (
    Everything::Constants->NODELET_NEGLECTEDDRAFTS,
    Everything::Constants->NODELET_FORREVIEW,
    Everything::Constants->NODELET_MASTERCONTROL,
);

# The macros an editor starts with
my %MACROS = (
    room   => '/say /msg $1 Just so you know - you are not in the default room, where most people stay. To get back into the main room, either visit [go outside], or: go to the top of the "other users" nodelet, pick "outside" from the dropdown list, and press the "Go" button.',
    newbie => "/say /msg \$1 Hello, your writeups could use a little work. Read [Everything University] and [Everything FAQ] to improve your current and future writeups. \$2+\n/say /msg \$1 If you have any questions, you can send me a private message by typing this in the chatterbox: /msg \$0 (Your message here.)",
    html   => '/say /msg $1 Your writeups could be improved by using some HTML tags, such as <p> , which starts a new paragraph. [Everything FAQ: Can I use HTML in my writeups?] lists the tags allowed here, and [E2 HTML tags] shows you how to use them.',
    wukill => '/say /msg $1 FYI - I removed your writeup $2+',
    nv     => q{/say /msg $1 Hey, I know that you probably didn't mean to, but advertising your writeups ("[nodevertising]") in the chatterbox isn't cool. Imagine if everyone did that - there would be no room for chatter.},
    misc1  => "/say /msg \$0 Use this for your own custom macro. See [macro FAQ] for information about macros.\n/say /msg \$0 If you have an idea of another thing to add that would be wanted by many people, give N-Wing a /msg.",
    misc2  => '/say /msg $0 Yup, this is an area for another custom macro.',
);

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $user = $REQUEST->user;
    my $VARS = $user->VARS;

    return [$self->HTTP_OK, { success => 0, error => 'Login required' }] if $user->is_guest;

    my $nodelets = $self->_nodelets($VARS);
    my $style    = $self->DB->getNode($self->CONF->default_style || 'Kernel Blue', 'stylesheet');

    return [$self->HTTP_OK, {
        success                 => 1,
        settingsPreferences     => { userstyle => $VARS->{userstyle} || '', map { $_ => _flag($VARS->{$_}) } @DISPLAY },
        advancedPreferences     => { repThreshold => _threshold($VARS->{repThreshold}), map { $_ => _flag($VARS->{$_}) } @ADVANCED },
        repThresholdDefault     => int($self->CONF->writeuplowrepthreshold),
        nodelets                => $nodelets,
        # int() here and below: a number used as a hash key would be sent as text afterwards
        nodeletSettings         => {
            map { int($_->{node_id}) => { num_newwus => int($VARS->{num_newwus} || 15), nw_nojunk => _flag($VARS->{nw_nojunk}) } }
            grep { $_->{title} eq 'New Writeups' } @$nodelets
        },
        availableNodelets       => [ grep { $user->is_editor || !$STAFF_NODELETS{ int $_->{node_id} } } @{ $self->_nodes_of_type('nodelet') } ],
        notificationPreferences => $self->_notifications($VARS),
        blockedUsers            => $self->_blocked_users($user),
        favoriteUsers           => $self->_favorite_users($user),
        availableStylesheets    => $self->_themes,
        defaultStylesheetId     => $style ? int($style->{node_id}) : 0,
        profileData             => $self->_profile($user),
        bookmarks               => $self->_bookmarks($user),
        ($user->is_editor ? (
            editorPreferences => { hidenodenotes => _flag($VARS->{hidenodenotes}) },
            macros            => _macros($VARS),
        ) : ()),
    }];
}

# A numeric preference as an integer. Old accounts can hold legacy values such as "off",
# which int() would warn about; anything that isn't a number reads as 0.
sub _flag {
    my ($value) = @_;
    return (defined $value && $value =~ /\A\s*-?[0-9]+\s*\z/) ? int($value) : 0;
}

# '' is the site's default, 'none' never hides, and anything else is a number
sub _threshold {
    my ($value) = @_;
    return '' unless defined $value;
    return $value =~ /\A\s+\z/ ? '0' : "$value";
}

# The viewer's nodelets, in their order
sub _nodelets {
    my ($self, $VARS) = @_;
    my @nodelets;
    for my $id (_ids($VARS->{nodelets})) {
        my $nodelet = $self->DB->getNodeById($id) or next;
        push @nodelets, { node_id => int($id), title => $nodelet->{title} };
    }
    return \@nodelets;
}

sub _nodes_of_type {
    my ($self, $type) = @_;
    my $rows = $self->DB->{dbh}->selectall_arrayref('SELECT node_id, title FROM node WHERE type_nodetype = ? ORDER BY title',
        {}, $self->DB->getType($type)->{node_id});
    return _references($rows);
}

# The stylesheets that can be a theme: not the basesheet, print and so on
sub _themes {
    my ($self) = @_;
    my %not_theme = map { lc $_ => 1 } Everything::Node::stylesheet->not_themes;
    return [ grep { !$not_theme{ lc $_->{title} } } @{ $self->_nodes_of_type('stylesheet') } ];
}

# Every kind of notification, and whether the viewer wants it
sub _notifications {
    my ($self, $VARS) = @_;

    my $settings = eval { JSON::decode_json($VARS->{settings} || '{}') };
    my $wanted   = ref $settings eq 'HASH' && ref $settings->{notifications} eq 'HASH' ? $settings->{notifications} : {};

    my $rows = $self->DB->{dbh}->selectall_arrayref(q{
        SELECT node.node_id, node.title, notification.description
        FROM node JOIN notification ON node.node_id = notification.notification_id
        WHERE node.type_nodetype = ? ORDER BY node.title},
        {}, $self->DB->getType('notification')->{node_id});

    my @notifications;
    for my $row (@$rows) {
        my ($id, $title, $description) = @$row;
        # Shown as plain text, so links lose their brackets: [link|text] and [link]
        $description //= '';
        $description =~ s/\[[^\]|]+\|([^\]]+)\]/$1/g;
        $description =~ s/\[([^\]]+)\]/$1/g;
        push @notifications, { node_id => int($id), title => $title, description => $description, enabled => $wanted->{$id} ? 1 : 0 };
    }
    return \@notifications;
}

# Users whose writeups the viewer hides, or whose messages they block, or both
sub _blocked_users {
    my ($self, $user) = @_;

    my %hidden  = map { $_ => 1 } _ids($user->VARS->{unfavoriteusers});
    my %blocked = map { $_ => 1 } @{ $self->DB->{dbh}->selectcol_arrayref(
        'SELECT ignore_node FROM messageignore WHERE messageignore_id = ?', {}, $user->node_id) };

    my @users;
    my %either = (%hidden, %blocked);
    for my $id (sort { $a <=> $b } keys %either) {
        my $node = $self->DB->getNodeById($id) or next;
        next unless $node->{type}{title} =~ /\A(?:user|usergroup)\z/;
        push @users, {
            node_id        => int($node->{node_id}),
            title          => $node->{title},
            type           => $node->{type}{title},
            hide_writeups  => $hidden{$id}  ? 1 : 0,
            block_messages => $blocked{$id} ? 1 : 0,
        };
    }
    return \@users;
}

sub _favorite_users {
    my ($self, $user) = @_;
    return _references([ grep { $_->[2] == $self->DB->getType('user')->{node_id} } @{ $self->_linked($user, 'favorite') } ]);
}

# The bookmarks the viewer can still open. Most are writeups, e2nodes and people, which anyone can.
sub _bookmarks {
    my ($self, $user) = @_;
    my %open_to_all = map { $self->DB->getType($_)->{node_id} => 1 } qw(writeup e2node user);
    return _references([ grep { $open_to_all{ $_->[2] } || $self->APP->can_read_node_as($_->[0], $user) } @{ $self->_linked($user, 'bookmark') } ]);
}

# What the viewer has linked to in one way, by title: [node id, title, type]
sub _linked {
    my ($self, $user, $linktype) = @_;
    my $type = $self->DB->getNode($linktype, 'linktype') or return [];
    return $self->DB->{dbh}->selectall_arrayref(q{
        SELECT node.node_id, node.title, node.type_nodetype FROM links JOIN node ON links.to_node = node.node_id
        WHERE links.from_node = ? AND links.linktype = ? ORDER BY node.title},
        {}, $user->node_id, $type->{node_id});
}

sub _profile {
    my ($self, $user) = @_;
    my $node = $user->NODEDATA;
    my $VARS = $user->VARS;

    return {
        (map { $_ => $node->{$_} || '' } qw(realname email doctext imgsrc)),
        (map { $_ => $VARS->{$_} || '' } qw(mission specialties employment motto)),
        imgsrc_url    => $self->APP->homenode_image_url($node->{imgsrc}),
        # A new address waiting for confirmation from that address (#4908)
        pending_email => ($self->APP->pending_email_change($node) || {})->{email} // '',
    };
}

# An editor's chatterbox macros: their own text, or what each starts as. Brackets show as braces.
sub _macros {
    my ($VARS) = @_;
    my @macros;
    for my $name (sort keys %MACROS) {
        my $own  = $VARS->{"chatmacro_$name"} // '';
        my $text = length $own ? $own : $MACROS{$name};
        push @macros, { name => $name, text => $text =~ tr/[]/{}/r, enabled => length $own ? 1 : 0 };
    }
    return \@macros;
}

sub _ids {
    my ($list) = @_;
    return grep { /\A[0-9]+\z/ } map { s/\A\s+|\s+\z//gr } split /,/, $list // '';
}

sub _references {
    my ($rows) = @_;
    return [ map { +{ node_id => int($_->[0]), title => $_->[1] } } @$rows ];
}

__PACKAGE__->meta->make_immutable;
1;
