use Object::Pad;

class Everything::PureGatePage :isa(Everything::Page);

use namespace::autoclean;

=head1 NAME

Everything::PureGatePage - generic page instance for a pure-gate (skinny) controller

=head1 DESCRIPTION

A single generic Page used for every entry in L<Everything::PureGates>: it carries a static
contentData payload and returns it from buildReactData, so a skinny page needs no dedicated
C<Everything::Page::*> module. L<Everything::Controller>'s C<_build_page_table> builds one of these
per registry entry (#4513).

Lives OUTSIDE C<Everything/Page/> on purpose: L<Everything::PluginFactory> instantiates every
C<Everything::Page::*> module it finds with a bare C<new()>, and this class needs its C<content>.

=cut

field $content :param;

method buildReactData {
    # Shallow copy so a caller can't mutate the shared registry payload.
    return { %$content };
}

=head2 with_security($role)

The class for a gate only some people may see: the one at the end of this file with
C<Everything::Security::$role>. A name that isn't one of the roles below gives a page nobody can
see, so a typo in the registry can't open one up.

=cut

my %ROLES = map { $_ => 1 } qw(Permissive NoGuest StaffOnly StaffOrDeveloper);

sub known_role { my ($class, $role) = @_; return $ROLES{ $role // '' } ? 1 : 0; }

sub with_security {
    my ($class, $role) = @_;
    $role = 'Nobody' unless $class->known_role($role);
    return "Everything::PureGatePage::$role";
}

class Everything::PureGatePage::Permissive :isa(Everything::PureGatePage) :does(Everything::Security::Permissive);
class Everything::PureGatePage::NoGuest :isa(Everything::PureGatePage) :does(Everything::Security::NoGuest);
class Everything::PureGatePage::StaffOnly :isa(Everything::PureGatePage) :does(Everything::Security::StaffOnly);
class Everything::PureGatePage::StaffOrDeveloper :isa(Everything::PureGatePage) :does(Everything::Security::StaffOrDeveloper);
class Everything::PureGatePage::Nobody :isa(Everything::PureGatePage) :does(Everything::Security::Nobody);

1;

=head1 SEE ALSO

L<Everything::PureGates>, L<Everything::Controller>, L<Everything::Page>

=cut
