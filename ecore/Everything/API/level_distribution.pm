use Object::Pad;

class Everything::API::level_distribution :isa(Everything::API);

use namespace::autoclean;
use Everything::Node::user;
use Everything::Settings;

=head1 NAME

Everything::API::level_distribution - active users per level

=head1 DESCRIPTION

Public count of active users (logged in within the last month) at each level, with level titles.
Moved out of C<Everything::Page::level_distribution>'s buildReactData (#4546): the Page is a pure gate.

  GET /api/level_distribution

=cut

sub routes { return { 'GET /' => 'list' }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB  = $self->DB;

    # From their rows alone, as a month of visitors is more people than a server keeps nodes. Some were given a level.
    my $rows = $DB->{dbh}->selectall_arrayref(q{
        SELECT experience, numwriteups, (SELECT MAX(paramvalue) FROM nodeparam WHERE node_id = user_id AND paramkey = 'level_override')
        FROM user WHERE lasttime >= DATE_ADD(CURDATE(), INTERVAL -1 MONTH) AND user_id != ?}, undef, $self->CONF->guest_user);
    my $lvlttl = Everything::Settings->named('level titles');

    my %levels;
    $levels{ $_->[2] || 'Everything::Node::user'->level_for($_->[0] || 0, $_->[1] || 0) }++ for @$rows;

    my @level_data;
    foreach my $level_num (sort { $levels{$b} <=> $levels{$a} } keys %levels) {
        push @level_data, {
            level => int($level_num),
            title => $lvlttl->{$level_num} || '',
            count => int($levels{$level_num}),
        };
    }

    return [$self->HTTP_OK, { success => 1, levels => \@level_data }];
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
