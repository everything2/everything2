package Everything::API::alphabetizer;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::alphabetizer - how the Alphabetizer opens for this viewer

=head1 DESCRIPTION

  GET /api/alphabetizer

The options they saved: C<separator> (0 none, 1 a line break, 2 list items) and the flags
C<sort_order> (reverse), C<ignore_case> and C<format_links>. The sorting itself is done in the browser.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $VARS = $REQUEST->user->VARS;

    return [$self->HTTP_OK, {
        success      => 1,
        separator    => ($VARS->{alphabetizer_sep} // '') =~ /\A([12])\z/ ? "$1" : '0',
        sort_order   => $VARS->{alphabetizer_sortorder} ? 1 : 0,
        ignore_case  => $VARS->{alphabetizer_case} ? 0 : 1,    # they save "mind the case"
        format_links => $VARS->{alphabetizer_format} ? 1 : 0,
    }];
}

__PACKAGE__->meta->make_immutable;
1;
