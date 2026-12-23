package Everything::API::security_monitor;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

use Everything::SecurityLog qw(SECLOG_FAILED_SIGNIN SECLOG_EMAIL_CHANGE);

=head1 NAME

Everything::API::security_monitor - the security log, by kind of event

=head1 DESCRIPTION

  GET /api/security_monitor
  GET /api/security_monitor?sectype=<event id>&startat=<n>

Editors and admins (an oppressor_superdoc since 2012, #4874). Lists the kinds of event that have
entries; with C<sectype>, also that kind's entries, 50 at a time. Failed sign-ins (the address
tried, against an account) and email changes (#4907) are for admins only.

=cut

my $PAGE_SIZE = 50;

sub routes { return { "/" => "list" }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $APP  = $self->APP;
    my $user = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, error => 'This page is restricted to editors.' }]
        unless $user->is_editor;

    my %admin_only = $user->is_admin ? () : (SECLOG_FAILED_SIGNIN, 1, SECLOG_EMAIL_CHANGE, 1);

    my @categories =
        map  { { id => int($_->{event_id}), name => $_->{name}, group => $_->{group}, count => int($_->{count}) } }
        sort { $a->{name} cmp $b->{name} }
        grep { $_->{count} > 0 && !$admin_only{ $_->{event_id} } }
        @{ $APP->seclog_event_counts };

    my $result = { success => 1, categories => \@categories };

    my $sectype = $REQUEST->param('sectype');
    if (defined $sectype && $sectype =~ /\A[0-9]+\z/ && !$admin_only{ int($sectype) }) {
        $sectype = int($sectype);
        my $startat = $REQUEST->param('startat') || 0;
        $startat =~ s/[^0-9]//g;
        $startat = int($startat || 0);

        my $page = $APP->seclog_entries($sectype, $startat, $PAGE_SIZE);

        $result->{viewing_type} = $sectype;
        $result->{entries}      = $page->{entries};
        $result->{startat}      = $startat;
        $result->{total}        = int($page->{total});
        $result->{page_size}    = $PAGE_SIZE;
    }

    return [$self->HTTP_OK, $result];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
