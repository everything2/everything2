use Object::Pad;

class Everything::API::oracle :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;

# POST /api/oracle/setvar -- admin-only raw user-var editor (#4405). Replaces the
# legacy render-time mutation in Everything::Page::the_oracle, which wrote ANOTHER
# user's vars off query params during buildReactData. The Oracle is the one
# sanctioned place to set an arbitrary var, so the power is contained in this
# single auditable endpoint and gated to gods -- deliberately NOT a generic
# "set any var" primitive, and NOT the allowlisted preferences API.

#
# GET /api/oracle/vars?user=<name>[&classic=1] -- a user's vars. The Oracle shows admins all of them
# and editors the few in %EDITOR_VARS; the Oracle Classic (classic=1) is admins only, and leaves out
# the node titles and links worked out here for the friendlier view.
# GET /api/oracle/var?user=<name>&var=<name> -- one var, for the edit form: admins only.
sub routes {
    return { 'GET /vars' => 'list_user_vars', 'GET /var' => 'show_user_var', 'POST /setvar' => 'set_user_var' };
}

my %EDITOR_VARS = map { $_ => 1 } qw(easter_eggs nodelets userstyle wuhead browser);
my %NEVER_LISTED = map { $_ => 1 } qw(noteletRaw noteletScreened);

# Vars holding one node id, and a list of them
my %NODE_VARS = map { $_ => 1 } qw(userstyle lastnoded current_nodelet group);
my %NODE_LIST_VARS = map { $_ => 1 }
    qw(nodelets bookbucket favorite_noders emailSubscribedusers nodetrail nodebucket can_weblog);

sub list_user_vars {
    my ($self, $REQUEST) = @_;
    my $DB       = $self->DB;
    my $user     = $REQUEST->user;
    my $is_admin = $user->is_admin;
    my $classic  = $REQUEST->param('classic') ? 1 : 0;

    return [$self->HTTP_OK, {success => 0, error => $classic
        ? 'Access denied. The Oracle Classic is restricted to administrators.'
        : 'Access denied. This tool is restricted to Content Editors and administrators.'}]
        unless $is_admin || (!$classic && $user->is_editor);

    my $name = $REQUEST->param('user');
    return [$self->HTTP_OK, {success => 0, error => 'A user is required'}] unless $name;

    my $target = $DB->getNode($name, 'user');
    return [$self->HTTP_OK, {success => 0, error => "User not found: $name"}] unless $target;

    my $vars = Everything::Settings->of($target);
    my @list;
    foreach my $key (sort keys %$vars) {
        next if $NEVER_LISTED{$key};
        next unless $is_admin || $EDITOR_VARS{$key};

        my $value = $vars->{$key} // '';
        my $entry = { key => $key, value => $value };

        if ($key eq 'ipaddy' && $value) {
            my $ip_hunter = $DB->getNode('IP Hunter', 'restricted_superdoc');
            $entry->{ip_hunter_id} = int($ip_hunter->{node_id}) if $ip_hunter;
        }

        unless ($classic) {
            if ($NODE_VARS{$key} && $value =~ /\A[0-9]+\z/) {
                my $node = $DB->getNodeById($value, 'light');
                if ($node) {
                    $entry->{resolved_title} = $node->{title};
                    $entry->{resolved_id}    = int($value);
                }
            }
            if ($NODE_LIST_VARS{$key}) {
                my @resolved;
                foreach my $id (grep { /\A[0-9]+\z/ } split /,/, $value) {
                    my $node = $DB->getNodeById($id, 'light');
                    push @resolved, $node
                        ? { node_id => int($id), title => $node->{title} }
                        : { node_id => int($id), title => '[deleted]', missing => 1 };
                }
                $entry->{resolved_list} = \@resolved if @resolved;
            }
            $entry->{is_code}         = 1 if $key eq 'customstyle';
            $entry->{is_nodelet_list} = 1 if $key eq 'personal_nodelet';
        }

        push @list, $entry;
    }

    return [$self->HTTP_OK, {
        success  => 1,
        username => $target->{title},
        user_id  => int($target->{node_id}),
        vars     => \@list,
    }];
}

sub show_user_var {
    my ($self, $REQUEST) = @_;

    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $REQUEST->user->is_admin;

    my $name = $REQUEST->param('user');
    my $var  = $REQUEST->param('var');
    return [$self->HTTP_OK, {success => 0, error => 'A user and a variable name are required'}]
        unless $name && $var;

    my $target = $self->DB->getNode($name, 'user');
    return [$self->HTTP_OK, {success => 0, error => "User not found: $name"}] unless $target;

    return [$self->HTTP_OK, {
        success  => 1,
        username => $target->{title},
        var_name => $var,
        value    => Everything::Settings->of($target)->{$var} // '',
    }];
}

sub set_user_var {
    my ($self, $REQUEST) = @_;

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {success => 0, error => 'Admin access required'}]
        unless $user->is_admin;

    my $data   = $REQUEST->JSON_POSTDATA;
    my $target = $data->{user};
    my $var    = $data->{var};
    my $value  = $data->{value};
    $value = '' unless defined $value;

    unless (defined $target && length $target && defined $var && length $var) {
        return [$self->HTTP_OK,
            {success => 0, error => 'A user and a variable name are required'}];
    }

    my $target_user = $self->DB->getNode($target, 'user');
    return [$self->HTTP_OK, {success => 0, error => "User not found: $target"}]
        unless $target_user;

    # Read-modify-write so only the one key changes (saving a single
    # key would wipe the rest of the user's vars).
    my $vars = Everything::Settings->of($target_user);
    $vars->{$var} = $value;
    Everything::Settings->save($target_user, $vars);
    $self->DB->updateNode($target_user, -1);

    # Audit the write (admin + var + target) to the dev log. Deliberately not a
    # node note: we just cleaned up Recent Node Notes, and the value can be
    # sensitive -- the security log is the better home if a durable channel is wanted.
    $self->devLog(
        "Oracle: " . $user->title . " set var '$var' on user " . $target_user->{title});

    return [$self->HTTP_OK, {
        success => 1,
        user    => $target_user->{title},
        var     => $var,
        value   => $value,
    }];
}


1;
