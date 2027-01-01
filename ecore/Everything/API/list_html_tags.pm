use Object::Pad;

class Everything::API::list_html_tags :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;

=head1 NAME

Everything::API::list_html_tags - the HTML a writeup may use

=head1 DESCRIPTION

  GET /api/list_html_tags

Public. C<approvedTags>: each approved tag, with its attributes separated by commas, or C<1> for none.

=cut

sub routes { return { 'GET /' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    return [$self->HTTP_OK, {
        success      => 1,
        approvedTags => Everything::Settings->named('approved html tags'),
    }];
}


1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
