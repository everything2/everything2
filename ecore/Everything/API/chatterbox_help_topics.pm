use Object::Pad;

class Everything::API::chatterbox_help_topics :isa(Everything::API);

use namespace::autoclean;
use Everything::Settings;

=head1 NAME

Everything::API::chatterbox_help_topics - the chatterbox's /help topics

=head1 DESCRIPTION

  GET /api/chatterbox_help_topics

Every topic and its text, and C<helpuser>, the user the answers come from. Public.

=cut

sub routes { return { 'GET /' => 'show' }; }

sub show {
    my ($self, $REQUEST) = @_;

    my $topics = $self->DB->getNode('help topics', 'setting');
    return [$self->HTTP_OK, { success => 0, error => 'The help topics are missing.' }] unless $topics;

    my $helpuser = $self->DB->getNode('Virgil', 'user');
    return [$self->HTTP_OK, {
        success    => 1,
        helpuser   => $helpuser ? { node_id => int($helpuser->{node_id}), title => $helpuser->{title} } : undef,
        helptopics => Everything::Settings->of($topics) || {},
    }];
}

1;
