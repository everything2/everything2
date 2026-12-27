package Everything::API::bad_spellings_listing;

use Moose;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::bad_spellings_listing - the common bad spellings the writeup hints look for

=head1 DESCRIPTION

  GET /api/bad_spellings_listing

Public. The C<bad spellings en-US> setting as C<spellings>, by the misspelling, and whether the viewer
has turned the hint off. C<total_count> also counts the entries that aren't spellings.

=cut

sub routes { return { '/' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;

    my $setting = $self->DB->getNode('bad spellings en-US', 'setting')
        or return [$self->HTTP_OK, { success => 0, error => 'Error: unable to get spelling setting.' }];
    my $words = $self->APP->getVars($setting)
        or return [$self->HTTP_OK, { success => 0, error => 'Error: unable to get spelling information.' }];

    my @spellings;
    foreach my $key (sort keys %$words) {
        next if $key =~ /\A_/ || $key eq 'nwing';
        push @spellings, { invalid => $key =~ tr/_/ /r, correction => $words->{$key} };
    }

    return [$self->HTTP_OK, {
        success           => 1,
        spellings         => \@spellings,
        shown_count       => 0 + @spellings,
        total_count       => 0 + keys %$words,
        user_has_disabled => $REQUEST->user->VARS->{nohintSpelling} ? \1 : \0,
        setting_node_id   => int($setting->{node_id}),
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
