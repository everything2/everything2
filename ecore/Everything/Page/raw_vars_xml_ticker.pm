use Object::Pad;

class Everything::Page::raw_vars_xml_ticker :isa(Everything::Page) :does(Everything::XMLTicker);

use namespace::autoclean;
use Everything::Settings;

sub mimetype { return 'application/xml' }

=head1 NAME

Everything::Page::raw_vars_xml_ticker - Raw Vars XML Ticker

=head1 DESCRIPTION

Returns XML listing the user's exportable vars (user preferences).
Only available to logged-in users (guests see empty XML).

=head1 METHODS

=head2 generate_xml($REQUEST, $node)

Generates XML listing user's exportable variable settings.

=cut

sub generate_xml {
    my ($self, $REQUEST, $node) = @_;
    my $USER = $REQUEST->user->NODEDATA;
    my $VARS = Everything::Settings->of($USER);
    my $XG = $self->xml_generator;

    my @keys;
    unless($REQUEST->user->is_guest) {
        my $ev = Everything::Settings->named('exportable vars');

        foreach(keys %$ev) {
            next unless $$VARS{$_};
            push @keys, $XG->key({name => $_}, $$VARS{$_}), "\n";
        }
    }

    return $self->xml_header() . $XG->vars(@keys);
}

1;

=head1 SEE ALSO

L<Everything::Page>, L<Everything::XMLTicker>

=cut
