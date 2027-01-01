use Object::Pad;

class Everything::API::nodeforbiddance :isa(Everything::API);

use namespace::autoclean;
use Everything::Links;

# POST /api/nodeforbiddance/{forbid,unforbid} -- admin-only (#4408). Replaces the
# render-time nodelock mutations in Everything::Page::node_forbiddance, where a
# POST `forbid` and (worse) a GET `?unforbid=` link wrote nodelock inside
# buildReactData. The page node is a restricted_superdoc, but an /api/ route
# bypasses node perms, so all of these gate on is_admin here.
#
# GET /api/nodeforbiddance -- who is forbidden, by whom and why. The reason is HTML, with its
# [links] made.

sub routes {
    return {
        'GET /'          => 'forbidden_users',
        'POST /forbid'   => 'forbid_user',
        'POST /unforbid' => 'unforbid_user',
    };
}

sub forbidden_users {
    my ($self, $REQUEST) = @_;
    my $DB = $self->DB;

    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $REQUEST->user->is_admin;

    my $locks = $DB->{dbh}->selectall_arrayref(
        'SELECT nodelock_node, nodelock_user, nodelock_reason, title FROM nodelock JOIN node ON node_id = nodelock_node WHERE type_nodetype = ?',
        { Slice => {} }, $DB->getType('user')->{node_id});

    my @forbidden;
    foreach my $lock (@$locks) {
        my $by = $DB->getNodeById($lock->{nodelock_user});
        push @forbidden, {
            user_id         => int($lock->{nodelock_node}),
            user_title      => $lock->{title},
            forbidder_id    => $by ? int($by->{node_id}) : 0,
            forbidder_title => $by ? $by->{title} : 'unknown',
            reason          => $lock->{nodelock_reason} ? Everything::Links->in_text($lock->{nodelock_reason}) : '',
        };
    }

    return [$self->HTTP_OK, {success => 1, forbidden_users => \@forbidden}];
}

sub forbid_user {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $user->is_admin;

    my $data   = $REQUEST->JSON_POSTDATA;
    my $target = $data->{user};
    my $reason = defined $data->{reason} ? $data->{reason} : '';

    return [$self->HTTP_OK, {success => 0, error => 'A username is required'}]
        unless (defined $target && length $target);

    my $fusr = $self->DB->getNode($target, 'user');
    return [$self->HTTP_OK, {success => 0, error => "User not found: $target"}]
        unless $fusr;

    # Idempotent -- don't stack duplicate nodelock rows (the page didn't guard this).
    my $existing = $self->DB->sqlSelect('nodelock_node', 'nodelock',
        'nodelock_node=' . $fusr->{user_id});
    unless ($existing) {
        $self->DB->sqlInsert('nodelock', {
            nodelock_node   => $fusr->{user_id},
            nodelock_user   => $user->node_id,
            nodelock_reason => $reason,
        });
    }

    $self->devLog(
        "Node forbiddance: " . $user->title . " forbade " . $fusr->{title});

    return [$self->HTTP_OK, {
        success => 1,
        message => 'It is done...they have been forbidden',
        user    => $fusr->{title},
    }];
}

sub unforbid_user {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $user->is_admin;

    my $data = $REQUEST->JSON_POSTDATA;
    my $uid  = $data->{user_id};
    return [$self->HTTP_OK, {success => 0, error => 'A numeric user_id is required'}]
        unless (defined $uid && $uid =~ /^\d+$/);

    $self->DB->sqlDelete('nodelock', 'nodelock_node=' . int($uid));

    $self->devLog(
        "Node forbiddance: " . $user->title . " unforbade user $uid");

    return [$self->HTTP_OK, {
        success => 1,
        message => 'It is done...they are free',
    }];
}


1;
