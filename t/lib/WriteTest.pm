package WriteTest;

use strict;
use warnings;

=head1 NAME

WriteTest - members, nodes and checks for testing write APIs through the real app

=head1 SYNOPSIS

    use WriteTest;
    my $t = WriteTest->new('gifts') or plan skip_all => 'app.psgi unavailable';
    my ($giver, $friend) = map { $t->member(GP => 100) } 1 .. 2;    # node ids
    $t->refused([ guest => undef, member => $giver ], '/api/some/tool', { user => $t->title($friend) });
    my $r = $t->post($t->root, '/api/some/tool', { user => $t->title($friend) });
    is_deeply($t->balances($friend), { GP => 110, experience => 0, votesleft => 0, karma => 0, sanctity => 0 });
    $t->nobody_visited;    # last subtest: nobody's last visit moved but the ones who sent requests
    done_testing();

=head1 DESCRIPTION

Everything made here has a name of its own and is removed at the end, with the links, notes,
messages and log entries about it. Clean up anything else with C<< $t->at_end(sub { ... }) >>.

The staff (C<root>, C<editor>, C<chanop>) are the seed accounts, because putting a throwaway member
in a shared usergroup races with other tests. Only let them act; don't test changes to them.

=cut

use Test::More;
use Everything;
use Everything::Settings;
use TestSeed;
use TestRoute;

my $AGES_AGO = '2020-01-01 00:00:00';
my @BALANCES = qw(GP experience votesleft karma sanctity);
my @open;

sub new {
    my ($class, $label) = @_;
    initEverything('everything');
    my $route = TestRoute->new($Everything::DB) or return;
    my $self = bless {
        label => $label, stamp => "$label $$ " . time(), route => $route, DB => $Everything::DB, APP => $Everything::APP,
        nodes => [], members => [], acted => {}, at_end => [],
        first_log => int($Everything::DB->sqlSelect('MAX(seclog_id)', 'seclog') || 0),
        first_message => int($Everything::DB->sqlSelect('MAX(message_id)', 'message') || 0),
    }, $class;
    $self->{$_->[0]} = $self->{DB}->getNode($_->[1], 'user')->{node_id}
        for [ root => 'root' ], [ editor => 'genericeditor' ], [ chanop => 'genericchanop' ];
    push @open, $self;
    return $self;
}

sub DB     { return $_[0]{DB} }
sub APP    { return $_[0]{APP} }
sub route  { return $_[0]{route} }
sub root   { return $_[0]{root} }
sub editor { return $_[0]{editor} }
sub chanop { return $_[0]{chanop} }
sub stamp  { return $_[0]{stamp} }    # what every title made here starts with
sub status { return $_[0]{route}->status }

# A new member, by id. Options are TestSeed::make_user's, and vars => { ... }
sub member {
    my ($self, %o) = @_;
    my $vars = delete $o{vars};
    my $id = TestSeed::make_user($self->{DB}, $self->{APP}, label => $self->{label}, password => 'blah', lasttime => $AGES_AGO, %o)->{node_id};
    push @{ $self->{members} }, $id;
    $self->set_vars($id, %$vars) if $vars;
    return $id;
}

# A new node, by id: "<stamp> <title>". Any type: root makes it, whoever its author is.
sub node {
    my ($self, $title, $type, $author, $data) = @_;
    my $DB = $self->{DB};
    my $id = $DB->insertNode("$self->{stamp} $title", $type, $DB->getNodeById($self->{root}), $data || {}, 1)
        or die "could not make the $type '$title'";
    push @{ $self->{nodes} }, $id;
    $DB->sqlUpdate('node', { author_user => $author }, "node_id=$id") if $author;
    $self->fresh($id);
    return $id;
}

# A writeup in an e2node, as publishing leaves it: in the group, with its draft row
sub writeup {
    my ($self, $e2node, $author, %data) = @_;
    my $DB = $self->{DB};
    my $id = $DB->insertNode($self->title($e2node) . ' (thing)', 'writeup', $DB->getNodeById($author),
        { parent_e2node => $e2node, doctext => 'A writeup.', wrtype_writeuptype => $DB->getNode('thing', 'writeuptype')->{node_id},
          publishtime => scalar $DB->sqlSelect('NOW()'), %data }, 1);
    push @{ $self->{nodes} }, $id;
    $DB->sqlInsert('draft', { draft_id => $id, publication_status => 0 }) unless $self->count('draft', "draft_id=$id");
    $DB->insertIntoNodegroup($DB->getNodeById($e2node, 'force'), -1, $id);
    return $id;
}

# A node some request made, to be removed at the end
sub adopt { my ($self, @ids) = @_; push @{ $self->{nodes} }, grep { $_ } @ids; return $ids[0]; }

sub post { my ($self, $as, @request) = @_; $self->_acts($as); return $self->{route}->post($as, @request); }
sub get  { my ($self, $as, @request) = @_; $self->_acts($as); return $self->{route}->get($as, @request); }
sub put  { my ($self, $as, @request) = @_; $self->_acts($as); return $self->{route}->put($as, @request); }
sub delete { my ($self, $as, @request) = @_; $self->_acts($as); return $self->{route}->delete($as, @request); }    ## no critic (ProhibitBuiltinHomonyms)
sub _acts { my ($self, $as) = @_; $self->{acted}{$as} = 1 if $as; return; }

# Nobody in the list may do this: [ guest => undef, member => $id ]. A refusal is HTTP 200 unless
# the endpoint has an older rule: { status => 403 }. One that isn't a POST: { method => 'delete' }.
sub refused {
    my ($self, $who, $path, $body, $rule) = @_;
    my $expected = ($rule || {})->{status} || 200;
    my @who = @$who;
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    while (my ($name, $as) = splice @who, 0, 2) {
        my $method = ($rule || {})->{method} || 'post';
        my $r = $self->$method($as, $path, $body);
        my $ok = ref $r eq 'HASH' && !$r->{success} && $self->status == ($as ? $expected : ($rule || {})->{guest} || $expected);
        ok($ok, "$path: not for a $name") or diag('HTTP ' . $self->status . ' ', explain($r));
    }
    return;
}

# Straight from the database
sub field { my ($self, $what, $table, $where) = @_; return scalar $self->{DB}->sqlSelect($what, $table, $where); }
sub count { my ($self, $table, $where) = @_; return int($self->field('COUNT(*)', $table, $where) || 0); }
sub fresh { my ($self, $id) = @_; return $self->{DB}->getNodeById($id, 'force'); }
sub title { my ($self, $id) = @_; return $self->field('title', 'node', 'node_id=' . int($id)); }
sub vars  { my ($self, $id) = @_; return Everything::Settings->of($self->fresh($id)) || {}; }

sub set_vars {
    my ($self, $id, %new) = @_;
    my $node = $self->fresh($id);
    my $vars = Everything::Settings->of($node) || {};
    for my $key (keys %new) { if (defined $new{$key}) { $vars->{$key} = $new{$key} } else { delete $vars->{$key} } }
    Everything::Settings->save($node, $vars);
    return;
}

sub balances {
    my ($self, $id) = @_;
    my $row = $self->{DB}->sqlSelectHashref(join(',', @BALANCES), 'user', "user_id=$id");
    return { map { $_ => int($row->{$_} || 0) } @BALANCES };
}

# The member's balances are what they were, but for these changes
sub moved {
    my ($self, $id, $before, $changes, $name) = @_;
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    return is_deeply($self->balances($id), { %$before, map { $_ => $before->{$_} + $changes->{$_} } keys %$changes }, $name);
}

# What the security log says about someone or something since the test began
sub logged {
    my ($self, $like) = @_;
    return $self->count('seclog', "seclog_id > $self->{first_log} AND seclog_details LIKE " . $self->{DB}->quote($like));
}

sub messages {
    my ($self, $to, $like) = @_;
    return $self->count('message', "message_id > $self->{first_message} AND for_user=$to AND msgtext LIKE " . $self->{DB}->quote($like));
}

# Being given, blocked or suspended isn't a visit
sub nobody_visited {
    my ($self) = @_;
    my @idle = grep { !$self->{acted}{$_} } @{ $self->{members} };
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    return is_deeply([ grep { $self->field('lasttime', 'user', "user_id=$_") ne $AGES_AGO } @idle ], [],
        scalar(@idle) . ' who sent no request have the last visit they had');
}

sub at_end { my ($self, $code) = @_; push @{ $self->{at_end} }, $code; return; }

sub _close {
    my ($self) = @_;
    my $DB = $self->{DB} or return;
    $_->() for @{ $self->{at_end} };
    my $ids = join ',', grep { $_ } @{ $self->{nodes} }, @{ $self->{members} };
    if ($ids) {
        $DB->sqlDelete('links',    "from_node IN ($ids) OR to_node IN ($ids)");
        $DB->sqlDelete('nodenote', "nodenote_nodeid IN ($ids)");
        $DB->sqlDelete('iplog',    "iplog_user IN ($ids)");
        $DB->sqlDelete('seclog',   "seclog_id > $self->{first_log} AND (seclog_user IN ($ids) OR seclog_subject IN ($ids))");
    }
    for my $id (@{ $self->{members} }) {
        my $title = $self->title($id) or next;
        $DB->sqlDelete('seclog', "seclog_id > $self->{first_log} AND seclog_details LIKE " . $DB->quote("%$title%"));
        $DB->sqlDelete('message', "message_id > $self->{first_message} AND for_user=0 AND msgtext LIKE " . $DB->quote("%$title%"));
    }
    $DB->sqlDelete('seclog', "seclog_id > $self->{first_log} AND seclog_details LIKE " . $DB->quote("%$self->{stamp}%"));
    for my $id (reverse @{ $self->{nodes} }) {
        my $node = $id && $self->fresh($id) or next;
        $DB->nukeNode($node, -1, 1, 1);
        $DB->sqlDelete($_, "${_}_id=$id") for qw(draft writeup document);
    }
    $DB->sqlDelete('tomb', "node_id IN ($ids)") if $ids;
    return;
}

END {
    my $exit = $?;
    $_->_close for @open;
    TestSeed::cleanup($Everything::DB) if @open;
    $? = $exit;    ## no critic (RequireLocalizedPunctuationVars)
}

1;
