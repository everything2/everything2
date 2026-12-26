package Everything::API::bounties;

use Moose;
use Everything qw(getVars setVars getNode);
use Digest::MD5 qw(md5_hex);
extends 'Everything::API';

=head1 NAME

Everything::API::bounties - Everything's Most Wanted bounty system

=head1 DESCRIPTION

The API backing the "Everything's Most Wanted" page. Replaces the server-side
C<op=>-style form processing the page used to do in C<_process_form> (guarded by
the C<verifyRequest>/C<verifyRequestHash> form-CSRF htmlcodes). All mutations
are now editor/level-gated API calls with their own auth, so those htmlcodes can
be retired (#4198).

Bounty data lives in a handful of C<setting> nodes:
  bounty order   -> { <number> => <sheriff title> }   ordered list
  outlaws        -> { <sheriff> => "[outlaw node]" }
  bounties       -> { <sheriff> => <reward GP or 'N/A'> }
  bounty comments-> { <sheriff> => <comment> }
  bounty number  -> { 1 => <max bounty #>, justice => <max justice #> }
  justice served -> { <number> => <citation> }

=head2 Endpoints

  GET  /api/bounties            -> read model (bounties, justice, current_bounty, limits)
  POST /api/bounties            -> post a new bounty       { outlaw, reward, comment }
  POST /api/bounties/remove     -> remove your own bounty
  POST /api/bounties/reward     -> award the GP bounty     { winner }
  POST /api/bounties/award      -> award a custom prize    { winner, prize }
  POST /api/bounties/yank       -> sheriff/admin removal   { removee }

=cut

my $MIN_LEVEL = 3;
my $BOUNTY_LOCK = 'e2_bounties';
our $LOCK_WAIT = 10;    # seconds a bounty change waits for another to finish

sub routes {
    return {
        ''       => 'list_or_create',
        'remove' => 'remove_bounty',
        'reward' => 'reward_bounty',
        'award'  => 'award_bounty',
        'yank'   => 'yank_bounty',
    };
}

# ---------------------------------------------------------------------------
# Read model -- shared by GET /api/bounties and the page's buildReactData.
# $USER is a user NODEDATA hashref.
# ---------------------------------------------------------------------------
sub build_state {
    my ($DB, $APP, $USER) = @_;

    my $vars = $APP->getVars($USER);

    my $user_level = $APP->getLevel($USER);
    my $is_sheriff = $APP->inUsergroup($USER, 'sheriffs') ? 1 : 0;
    my $is_admin   = $APP->isAdmin($USER) ? 1 : 0;
    my $user_gp    = $USER->{GP} || 0;

    my $has_bounty = $vars->{Bounty} ? 1 : 0;

    my $order_node    = $APP->node_by_name('bounty order', 'setting');
    my $outlaws_node  = $APP->node_by_name('outlaws', 'setting');
    my $bounties_node = $APP->node_by_name('bounties', 'setting');
    my $comments_node = $APP->node_by_name('bounty comments', 'setting');
    my $max_node      = $APP->node_by_name('bounty number', 'setting');
    my $justice_node  = $APP->node_by_name('justice served', 'setting');

    my $REQ = $order_node    ? $APP->getVars($order_node->NODEDATA)    : {};
    my $OUT = $outlaws_node  ? $APP->getVars($outlaws_node->NODEDATA)  : {};
    my $REW = $bounties_node ? $APP->getVars($bounties_node->NODEDATA) : {};
    my $COM = $comments_node ? $APP->getVars($comments_node->NODEDATA) : {};
    my $MAX = $max_node      ? $APP->getVars($max_node->NODEDATA)      : {};

    my $current_bounty;
    if ($has_bounty) {
        $current_bounty = {
            outlaw => $OUT->{ $USER->{title} } || '',
            reward => $REW->{ $USER->{title} } || 0,
        };
    }

    my $bounty_total = $MAX->{1} || 0;
    my @bounties;
    for my $i (1 .. $bounty_total) {
        next unless exists $REQ->{$i};
        my $requester = $REQ->{$i};
        push @bounties, {
            number    => $i,
            requester => $requester,
            outlaw    => $OUT->{$requester} || '',
            reward    => $REW->{$requester} || 'N/A',
            comment   => $COM->{$requester} || '',
        };
    }

    my $justice_vars = $justice_node ? $APP->getVars($justice_node->NODEDATA) : {};
    my $justice_max  = $MAX->{justice} || 0;
    my @justice_served;
    for my $i (reverse($justice_max - 4 .. $justice_max)) {
        next if $i < 1;
        next unless $justice_vars->{$i};
        push @justice_served, $justice_vars->{$i};
    }

    return {
        user_level     => $user_level,
        min_level      => $MIN_LEVEL,
        is_sheriff     => $is_sheriff,
        is_admin       => $is_admin,
        user_gp        => $user_gp,
        bounty_limit   => $vars->{GPoptout} ? 0 : int($user_gp / 10),
        has_bounty     => $has_bounty,
        current_bounty => $current_bounty,
        gp_optout      => $vars->{GPoptout} ? 1 : 0,
        bounties       => \@bounties,
        justice_served => \@justice_served,
        can_post       => ($user_level >= $MIN_LEVEL || $is_sheriff || $is_admin) ? 1 : 0,
    };
}

# GET -> read model; POST -> post a new bounty.
sub list_or_create {
    my ($self, $REQUEST) = @_;

    if (lc($REQUEST->request_method()) eq 'post') {
        return $self->_create_bounty($REQUEST);
    }

    my $user = $REQUEST->user;
    return [$self->HTTP_OK, {
        success => 1,
        %{ build_state($self->DB, $self->APP, $user->NODEDATA) },
    }];
}

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

sub _create_bounty {
    my ($self, $REQUEST) = @_;

    my $APP  = $self->APP;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    my $gate = $self->_require_poster($user);
    return $gate if $gate;

    my $data = $REQUEST->JSON_POSTDATA || {};

    # Look titles up as typed: the board renders them as text, so they aren't HTML-escaped
    # (escaping turned "Salt & Pepper" into a title that doesn't exist).
    my $outlaw = $data->{outlaw} // '';
    $outlaw =~ s/^\s+|\s+$//g;
    return $self->_fail('You must specify a node or nodeshell to be filled.') unless length $outlaw;

    my $reward = $data->{reward} // 0;
    $reward = 0 if $reward eq '' || $reward eq 'N/A';
    return $self->_fail('You must enter a bounty of 0 or greater.')
        unless $reward =~ /\A\s*[0-9]+(?:\.[0-9]*)?\s*\z/;
    $reward = int($reward);

    my $comment = $APP->encodeHTML($data->{comment} // '');
    $comment = '&nbsp;' if $comment eq '';

    my $outlaw_node = $DB->getNode($outlaw, 'e2node');
    return $self->_fail("No such node! Your 'Outlaw Node' must be a valid node or nodeshell.")
        unless $outlaw_node;
    $outlaw = $outlaw_node->{title};

    return $self->_one_at_a_time(sub {
        my $USER    = $self->_fresh_user($user->node_id);
        my $sheriff = $USER->{title};

        return $self->_fail('You already have a bounty posted. Remove it before posting another.')
            if $APP->getVars($USER)->{Bounty};

        my $bounty_limit = int(($USER->{GP} || 0) / 10);
        return $self->_fail('Your bounty is too high! Bounties cannot be greater than 10% of your total GP.')
            if $reward > $bounty_limit;

        my $order_node    = $self->_fresh_setting('bounty order');
        my $max_node      = $self->_fresh_setting('bounty number');
        my $bounties_node = $self->_fresh_setting('bounties');
        my $outlaws_node  = $self->_fresh_setting('outlaws');
        my $comments_node = $self->_fresh_setting('bounty comments');
        return $self->_fail('System error: bounty settings not found.')
            unless $order_node && $max_node && $bounties_node && $outlaws_node && $comments_node;

        # Deduct the staked GP up front.
        return $self->_fail('You have opted out of the GP system, so you can only post a bounty of 0 GP.')
            if $reward > 0 && !$APP->adjustGP($USER, -$reward);

        my $ORDER = $APP->getVars($order_node) || {};
        my $MAX   = $APP->getVars($max_node)   || {};

        my $bounty_num = ($MAX->{1} || 0) + 1;
        $MAX->{1} = $bounty_num;
        $ORDER->{$bounty_num} = $sheriff;
        setVars($order_node, $ORDER);
        setVars($max_node, $MAX);

        my $vars = $APP->getVars($USER);
        $vars->{Bounty}       = 1;
        $vars->{BountyNumber} = $bounty_num;
        setVars($USER, $vars);

        my $REW = $APP->getVars($bounties_node) || {};
        $REW->{$sheriff} = $reward || 'N/A';
        setVars($bounties_node, $REW);

        my $OUT = $APP->getVars($outlaws_node) || {};
        $OUT->{$sheriff} = "[$outlaw]";
        setVars($outlaws_node, $OUT);

        my $COM = $APP->getVars($comments_node) || {};
        $COM->{$sheriff} = $comment;
        setVars($comments_node, $COM);

        return $self->_ok('Your bounty has been posted!');
    });
}

sub remove_bounty {
    my ($self, $REQUEST) = @_;
    my $APP  = $self->APP;
    my $user = $REQUEST->user;

    # Whoever posted one can take it back, whatever their level is now
    return $self->_fail('You must be logged in.') if $user->is_guest;

    return $self->_one_at_a_time(sub {
        my $USER = $self->_fresh_user($user->node_id);
        return $self->_fail("You don't have a bounty posted.") unless $APP->getVars($USER)->{Bounty};

        my $reward = $self->_reward_for($USER->{title});
        $self->_refund($USER, $reward);
        $self->_clear_bounty($USER);

        my $msg = 'Your bounty has been removed';
        $msg .= ", and the bounty you posted of $reward GP has been returned to your account" if $reward > 0;
        return $self->_ok("$msg.");
    });
}

sub reward_bounty {
    my ($self, $REQUEST) = @_;
    return $self->_pay_out($REQUEST, 'reward');
}

sub award_bounty {
    my ($self, $REQUEST) = @_;
    return $self->_pay_out($REQUEST, 'award');
}

# reward (GP only) and award (GP + custom prize) share almost everything.
sub _pay_out {
    my ($self, $REQUEST, $kind) = @_;
    my $APP = $self->APP;
    my $DB  = $self->DB;
    my $user = $REQUEST->user;

    my $gate = $self->_require_poster($user);
    return $gate if $gate;

    my $data = $REQUEST->JSON_POSTDATA || {};

    my $winner = $data->{winner} // '';
    $winner =~ s/^\s+|\s+$//g;
    my $prize  = $kind eq 'award' ? $APP->encodeHTML($data->{prize} // '') : '';

    return $self->_fail("You must name a winner.") unless length $winner;
    my $found = $DB->getNode($winner, 'user');
    return $self->_fail("The user '$winner' doesn't exist!") if !$found || $APP->isGuest($found);
    return $self->_fail('You cannot reward yourself!') if $found->{node_id} == $user->node_id;

    return $self->_one_at_a_time(sub {
        my $USER = $self->_fresh_user($user->node_id);
        return $self->_fail("You don't have a bounty posted.") unless $APP->getVars($USER)->{Bounty};

        my $sheriff = $USER->{title};
        my $target  = $self->_fresh_user($found->{node_id});
        $winner = $target->{title};

        my $reward = $self->_reward_for($sheriff);
        my $outlaws_node = $self->_fresh_setting('outlaws');
        my $outlaw = ($outlaws_node ? $APP->getVars($outlaws_node)->{$sheriff} : '') || 'unknown';

        return $self->_fail("$winner has opted out of the GP system, so they can't be paid the $reward GP.")
            if $reward > 0 && !$APP->adjustGP($target, $reward);
        $self->_clear_bounty($USER);

        my ($citation, $msg);
        if ($kind eq 'award') {
            $citation = "[$winner] rounded up $outlaw and earned a bounty from [$sheriff] of $prize";
            $citation .= " and $reward GP" if $reward > 0;
            $citation .= "!";
            $msg = "User [$winner] has been awarded a bounty of $prize";
            $msg .= " and $reward GP" if $reward > 0;
            $msg .= "!";
        } else {
            $citation = "[$winner] tracked down $outlaw and earned $reward GP from [$sheriff]!";
            $msg = "User [$winner] has been rewarded the bounty of $reward GP.";
        }
        $self->_record_justice($citation);

        return $self->_ok($msg);
    });
}

sub yank_bounty {
    my ($self, $REQUEST) = @_;
    my $APP  = $self->APP;
    my $DB   = $self->DB;
    my $user = $REQUEST->user;

    my $USER = $user->NODEDATA;
    unless ($APP->inUsergroup($USER, 'sheriffs') || $APP->isAdmin($USER)) {
        return $self->_fail('Only sheriffs or admins can remove another user\'s bounty.');
    }

    my $data    = $REQUEST->JSON_POSTDATA || {};
    my $removee = $data->{removee} // '';
    $removee =~ s/^\s+|\s+$//g;
    return $self->_fail('You must name a user.') unless length $removee;

    my $found = $DB->getNode($removee, 'user');
    return $self->_fail("The user '$removee' doesn't exist!") unless $found;

    return $self->_one_at_a_time(sub {
        my $target = $self->_fresh_user($found->{node_id});
        $removee = $target->{title};
        return $self->_fail("[$removee] doesn't have a bounty posted.") unless $APP->getVars($target)->{Bounty};

        my $refund = $self->_reward_for($target->{title});
        $self->_refund($target, $refund);
        $self->_clear_bounty($target);

        my $msg = "[$removee]'s bounty has been removed";
        $msg .= " and $refund GP has been returned to their account" if $refund > 0;
        return $self->_ok("$msg.");
    });
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Bounty changes move GP, so they run one at a time across workers, under a named
# database lock, on rows read fresh from the database inside it.
sub _one_at_a_time {
    my ($self, $code) = @_;
    my $dbh = $self->DB->{dbh};

    my ($got) = eval { $dbh->selectrow_array('SELECT GET_LOCK(?, ?)', undef, $BOUNTY_LOCK, $LOCK_WAIT) };
    return $self->_fail('The bounty board is busy. Please try again in a moment.') unless $got;

    my $result;
    my $ok    = eval { $result = $code->(); 1 };
    my $error = $@;
    eval { $dbh->do('SELECT RELEASE_LOCK(?)', undef, $BOUNTY_LOCK); 1 }
        or warn "bounties: could not release the bounty lock: $@";
    die $error unless $ok;
    return $result;
}

sub _fresh_user {
    my ($self, $user_id) = @_;
    return $self->DB->getNodeById($user_id, 'force');
}

sub _fresh_setting {
    my ($self, $name) = @_;
    my $node = $self->DB->getNode($name, 'setting');
    return $node ? $self->DB->getNodeById($node->{node_id}, 'force') : undef;
}

# Give a removed bounty's stake back. It is the poster's own GP, so it goes back even if they have
# opted out of the GP system since. $USER is a fresh NODEDATA hashref.
sub _refund {
    my ($self, $USER, $amount) = @_;
    return unless $amount > 0;
    $USER->{GP} += $amount;
    $self->DB->updateNode($USER, -1);
    return;
}

# Clear a user's bounty: drop their Bounty var, their slots in the bounty order and
# their entries in the bounties, outlaws and comments settings. $USER is a fresh
# NODEDATA hashref.
sub _clear_bounty {
    my ($self, $USER) = @_;
    my $APP   = $self->APP;
    my $title = $USER->{title};

    my $vars = $APP->getVars($USER);
    $vars->{Bounty} = 0;
    setVars($USER, $vars);

    if (my $order_node = $self->_fresh_setting('bounty order')) {
        my $ORDER = $APP->getVars($order_node) || {};
        delete @{$ORDER}{ grep { ($ORDER->{$_} // '') eq $title } keys %$ORDER };
        setVars($order_node, $ORDER);
    }

    for my $name ('bounties', 'outlaws', 'bounty comments') {
        my $node = $self->_fresh_setting($name) or next;
        my $V = $APP->getVars($node) || {};
        next unless exists $V->{$title};
        delete $V->{$title};
        setVars($node, $V);
    }
    return;
}

# The GP reward staked on a sheriff's bounty (0 if none / 'N/A').
sub _reward_for {
    my ($self, $sheriff) = @_;
    my $node = $self->_fresh_setting('bounties');
    my $REW  = $node ? $self->APP->getVars($node) : {};
    my $reward = $REW->{$sheriff} // '';
    return $reward =~ /\A[0-9]+\z/ ? int($reward) : 0;
}

sub _record_justice {
    my ($self, $citation) = @_;
    my $APP = $self->APP;

    my $justice_node = $self->_fresh_setting('justice served');
    my $number_node  = $self->_fresh_setting('bounty number');
    return unless $justice_node && $number_node;

    my $JUST = $APP->getVars($justice_node) || {};
    my $NUM  = $APP->getVars($number_node)  || {};

    my $cites_num = ($NUM->{justice} || 0) + 1;
    $JUST->{$cites_num} = $citation;
    $NUM->{justice} = $cites_num;
    setVars($justice_node, $JUST);
    setVars($number_node, $NUM);
    return;
}

# Returns an error response if the user can't post a bounty, else undef.
sub _require_poster {
    my ($self, $user) = @_;
    my $APP = $self->APP;

    return $self->_fail('You must be logged in.') if $user->is_guest;

    my $USER = $user->NODEDATA;
    my $can = ($APP->getLevel($USER) >= $MIN_LEVEL)
        || $APP->inUsergroup($USER, 'sheriffs')
        || $APP->isAdmin($USER);
    return $self->_fail('You are not yet eligible to post bounties.') unless $can;
    return;
}

sub _ok   { return [$_[0]->HTTP_OK, { success => 1, message => $_[1] }]; }
sub _fail { return [$_[0]->HTTP_OK, { success => 0, error => $_[1] }]; }

# Spends from the member's own balances: one at a time, from fresh values
around [qw(_create_bounty remove_bounty)] => \&Everything::API::one_spend_at_a_time;

__PACKAGE__->meta->make_immutable;

1;
