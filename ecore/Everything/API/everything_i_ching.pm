package Everything::API::everything_i_ching;

use Moose;
use utf8;
use namespace::autoclean;
extends 'Everything::API';

=head1 NAME

Everything::API::everything_i_ching - cast a hexagram

=head1 DESCRIPTION

  GET /api/everything_i_ching

Public. A hexagram cast by the coin method and the one it changes into, each with its first writeup's
text. A new cast every time.

=cut

# Broken and full lines, bottom to top, and the e2node each figure is written up in
our %FIGURES = (
    'BBBBFB' => 'Shih, the army',
    'BFBBBB' => 'Pi, holding together (union)',
    'FFBFFF' => 'Hsiao Ch\'u, the taming power of the small',
    'FFFBFF' => 'Lu, treading (conduct)',
    'BBBFFF' => 'T\'ai, peace',
    'FFFBBB' => 'P\'i, standstill (stagnation)',
    'FFFFBF' => 'T\'ung Jo e\'n, fellowship with men',
    'FBFFFF' => 'Ta Yu, possession in great measure',
    'BBBFBB' => 'Ch\'ien, Modesty',
    'BBFBBB' => 'Yu, enthusiasm',
    'BFFBBF' => 'Sui, following',
    'FBBFFB' => 'Ku, Work on What Has Been Spoiled (Decay)',
    'FBFBBF' => 'Shih Ho, biting through',
    'FBBFBF' => 'Pi, grace',
    'FBBBBB' => 'Po, splitting apart',
    'BBBBBF' => 'Fu, return, the turning point',
    'BFFFBB' => 'Hsien, influence (wooing)',
    'BBFFFB' => 'Ho\' e\'ng, duration',
    'FBBBFF' => 'Sun, decrease',
    'FFBBBF' => 'I, increase',
    'BFFFFF' => 'Kuai, break-through (resoluteness)',
    'FFFFFB' => 'Kou, coming to meet',
    'BFFBFB' => 'K\'un, oppression (exhaustion)',
    'BFBFFB' => 'Ching, the well',
    'FFBFBB' => 'Chien, development (gradual progress)',
    'BBFBFF' => 'Kuei Mei, the marrying maiden',
    'BBFFBF' => 'Fo\'^e\'ng, abundance (fullness)',
    'FBFFBB' => 'Lu, the wanderer',
    'FFBBFB' => 'Huan, dispersion (dissolution)',
    'BFBBFF' => 'Chieh, limitation',
    'BFBFBF' => 'Chi Chi, after completion',
    'FBFBFB' => 'Wei Chi, before completion',
    'FFFFFF' => 'Ch\'ien, the creative',
    'BBBBBB' => 'K\'un, the receptive',
    'BFBBBF' => 'Chun, difficulty at the beginning',
    'FBBBFB' => 'Mo\'eng, youthful folly',
    'BFBFFF' => 'Hsu, waiting (nourishment)',
    'FFFBFB' => 'Sung, conflict',
    'BBBBFF' => 'Lin, approach',
    'FFBBBB' => 'Kuan, contemplation (view)',
    'FFFBBF' => 'Wu Wang, innocence (the unexpected)',
    'FBBFFF' => 'Ta Ch\'u, the taming power of the great',
    'FBBBBF' => 'I, the corners of the mouth (providing nourishment)',
    'BFFFFB' => 'Ta Kuo, preponderance of the great',
    'BFBBFB' => 'K\'an, the abysmal (water)',
    'FBFFBF' => 'Li, the clinging (fire)',
    'FFFFBB' => 'Tun, retreat',
    'BBFFFF' => 'Ta Chuang, the power of the great',
    'FBFBBB' => 'Chin, progress',
    'BBBFBF' => 'Ming I, darkening of the light',
    'FFBFBF' => 'Chai Jo\' e\'n, the family (the clan)',
    'FBFBFF' => 'K\'uei, opposition',
    'BFBFBB' => 'Chien, obstruction',
    'BBFBFB' => 'Hsieh, deliverence',
    'BFFBBB' => 'Ts\'ui, gathering together (massing)',
    'BBBFFB' => 'Shêng, pushing upward',
    'BFFFBF' => 'Ko, revolution (molting)',
    'FBFFFB' => 'Ting, the caldron',
    'BBFBBF' => 'Cho\'^e\'n, the arousing (shock, thunder)',
    'FBBFBB' => 'Ko\'^e\'n, keeping still, mountain',
    'FFBFFB' => 'Sun, the gentle (the penetrating, wind)',
    'BFFBFF' => 'Tui, the joyous (lake)',
    'FFBBFF' => 'Chung Fu, inner truth',
    'BBFFBB' => 'Hsiao Kuo, preponderance of the small'
);

sub routes { return { '/' => 'show' }; }

# The figure's e2node and its first writeup, or nothing.
sub _hexagram {
    my ($self, $pattern) = @_;
    my $DB = $self->DB;

    my $e2node  = $DB->getNode($FIGURES{$pattern}, 'e2node') or return;
    my $first   = ($e2node->{group} || [])->[0] or return;
    my $writeup = $DB->getNodeById($first);
    $writeup = undef unless $writeup && $writeup->{type}{title} eq 'writeup';
    return {
        name    => $FIGURES{$pattern},
        node_id => int($e2node->{node_id}),
        title   => $e2node->{title},
        pattern => $pattern,
        text    => $writeup ? $writeup->{doctext} : undef,
    };
}

sub show {
    my ($self, $REQUEST) = @_;

    # Three coins for each line. The second figure is the first with its changing lines changed.
    my @pset = qw(B F B F);
    my @sset = qw(F F B B);
    my ($pattern, $changed) = ('', '');
    for (1 .. 6) {
        my $coins = int(rand 2) + int(rand 2) + int(rand 2);
        $pattern .= $pset[$coins];
        $changed .= $sset[$coins];
    }

    my $primary   = $self->_hexagram($pattern);
    my $secondary = $primary && $self->_hexagram($changed);
    return [$self->HTTP_OK, { success => 0, error => 'The I-Ching hexagram writeups are not available in this database. This page requires the 64 hexagram writeup nodes to function.' }]
        unless $secondary;

    return [$self->HTTP_OK, { success => 1, primary => $primary, secondary => $secondary }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
