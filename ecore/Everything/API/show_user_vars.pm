package Everything::API::show_user_vars;

use Moose;
use namespace::autoclean;

extends 'Everything::API';

=head1 NAME

Everything::API::show_user_vars - a member's stored settings, for debugging

=head1 DESCRIPTION

  GET /api/show_user_vars
  GET /api/show_user_vars?username=<name>

Admins see everyone's: all the vars, and the user record without its password. An unknown name
shows their own. Developers see only their own, and only the vars listed below; C<username> is
ignored for them. Everyone else is refused.

=cut

my @DEVELOPER_KEYS = qw(
    borged coolnotification cools coolsafety
    emailSubscribedusers employment ipaddy level
    mission motto nick nodelets nohints nowhynovotes
    nullvote numborged numwriteups nwriteups
    personal_nodelet specialties
    can_weblog hidden_weblog
);

sub routes { return { "/" => "show" }; }

sub show {
    my ($self, $REQUEST) = @_;
    my $APP      = $self->APP;
    my $user     = $REQUEST->user;
    my $is_admin = $user->is_admin;
    my $is_edev  = $APP->isDeveloper($user->NODEDATA);

    return [$self->HTTP_OK, { success => 0, error => 'Ummmm... no.' }] unless $is_admin || $is_edev;

    my $inspect  = $user->NODEDATA;
    my $username = $REQUEST->param('username');
    $inspect = $self->DB->getNode($username, 'user') || $inspect if $is_admin && $username;

    my $vars = $APP->getVars($inspect) || {};
    my @keys = $is_admin ? keys %$vars : (@DEVELOPER_KEYS, grep { /\Ahide_weblog_[0-9]+\z/ } keys %$vars);

    # The user record is for admins only, and never its login details or anything that isn't plain text
    my %hidden    = map { $_ => 1 } ('vars', $self->DB->tomb_never_stores($inspect->{type_nodetype}));
    my @user_keys = $is_admin ? grep { !$hidden{$_} && !ref $inspect->{$_} } keys %$inspect : ();

    my $rows = sub {
        my ($from, @names) = @_;
        return [ map { { key => $_, value => $from->{$_} // '(null)' } } sort grep { length } @names ];
    };

    return [$self->HTTP_OK, {
        success      => 1,
        inspect_user => { node_id => int($inspect->{node_id}), title => $inspect->{title} },
        vars_data    => $rows->($vars, @keys),
        user_data    => $rows->($inspect, @user_keys),
    }];
}

__PACKAGE__->meta->make_immutable(inline_constructor => 0);
1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
