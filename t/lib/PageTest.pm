package PageTest;

use strict;
use warnings;

=head1 NAME

PageTest - who sees a node's page, and what the page is given, through the real app

=head1 SYNOPSIS

    use PageTest;
    my $t = PageTest->new('media') or plan skip_all => 'app.psgi unavailable';
    my $owner = $t->someone(owner => $t->member());                  # joins guest, member, editor and admin
    my $id = $t->node('a recording', 'recording', $owner, { ... });

    is($t->who_gets($id, 'display', 'recording'), 'guest member owner editor admin', 'everyone can read it');
    is($t->who_gets($id, 'edit', 'recording_edit'), 'owner admin', 'its owner and admins get the form');
    $t->sends(owner => $id, 'display', { 'recording.title' => '...', 'can_edit' => 1 }, 'what the page shows');

=head1 DESCRIPTION

A L<WriteTest> (members, nodes, cleanup) whose people have names. Every view is asked for twice, as
the page itself and from /api/pagestate, because each has its own way in.

=cut

use parent 'WriteTest';
use JSON;
use Test::More;

my $NOT_SENT = '(not sent)';

sub new {
    my ($class, $label) = @_;
    my $self = $class->SUPER::new($label) or return;
    $self->{who}   = { guest => undef, member => $self->member(), editor => $self->editor, admin => $self->root };
    $self->{roles} = [qw(guest member editor admin)];
    return $self;
}

# One more person to ask as; they come before the staff
sub someone {
    my ($self, $name, $id) = @_;
    $self->{who}{$name} = $id;
    splice @{ $self->{roles} }, -2, 0, $name;
    return $id;
}

sub id_of { my ($self, $name) = @_; return $self->{who}{$name}; }

# The page's React data for one of the people. When they get no page, what they get instead: an
# address in ->{redirect}, or ->{error}. $params is any more of the address ('a=1&b=2').
sub data {
    my ($self, $name, $id, $view, $params) = @_;
    my $r = $self->get($self->_as($name), "/api/pagestate?node_id=$id&" . _query($view, $params));
    return $r->{contentData} || { map { $_ => $r->{$_} } grep { defined $r->{$_} } qw(redirect error) };
}

# The same, from the page as a browser gets it
sub page_data {
    my ($self, $name, $id, $view, $params) = @_;
    return $self->page_at($name, "/node/$id?" . _query($view, $params));
}

sub page_at {
    my ($self, $name, $address) = @_;
    $self->get($self->_as($name), $address);
    my ($json) = ($self->route->content // '') =~ m{<script id="nodeinfojson"[^>]*>e2 = (.*?)</script>}s;
    return $json ? JSON->new->decode($json)->{contentData} || {} : {};
}

# The names of everyone whose page is this React view, e.g. "owner admin". Someone who gets it only
# one of the two ways, or a server error, is marked.
sub who_gets {
    my ($self, $id, $view, $type) = @_;
    my @got;
    for my $name (@{ $self->{roles} }) {
        my $api    = ($self->data($name, $id, $view)->{type}      // '') eq $type;
        my $page   = ($self->page_data($name, $id, $view)->{type} // '') eq $type;
        my $status = $self->status;
        push @got, $status >= 500 ? "$name (HTTP $status)" : $api && $page ? $name
            : $api ? "$name (only from the API)" : $page ? "$name (only as a page)" : ();
    }
    return "@got";
}

# The view has these values, given by path: { 'recording.read_by.title' => 'root' }. An array's
# elements go by number, and 'members.#' is how many there are.
sub sends {
    my ($self, $name, $id, $view, $expected, $test) = @_;
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    return $self->has($self->data($name, $id, $view), $expected, $test);
}

sub has {
    my ($self, $data, $expected, $test) = @_;
    local $Test::Builder::Level = $Test::Builder::Level + 1;
    return is_deeply({ map { $_ => _at($data, $_) } keys %$expected }, $expected, $test);
}

sub _at {
    my ($at, $path) = @_;
    for my $key (split /\./, $path) {
        if    (ref $at eq 'ARRAY') { $at = $key eq '#' ? scalar @$at : $key < @$at ? $at->[$key] : $NOT_SENT; }
        elsif (ref $at eq 'HASH')  { $at = exists $at->{$key} ? $at->{$key} : $NOT_SENT; }
        else                       { return $NOT_SENT; }
    }
    return $at;
}

sub _query { my ($view, $params) = @_; return 'displaytype=' . ($view || 'display') . ($params ? "&$params" : ''); }

sub _as {
    my ($self, $name) = @_;
    die "nobody here is called '$name'" unless exists $self->{who}{$name};
    return $self->{who}{$name};
}

1;
