package Everything::API::sanctify;

use Moose;
extends 'Everything::API';

=head1 Everything::API::sanctify

API for the Sanctify feature - allows users to gift GP to other users.

Requirements:
- User must be Level 11+ (or Editor)
- User must have at least 10 GP
- Neither user may have GPoptout enabled
- Cannot sanctify yourself (unless admin)

Actions:
- Transfers 10 GP from giver to recipient
- Increments recipient's sanctity count
- Sends Cool Man Eddie notification

The rules and effects live in Everything::Application::sanctify_user, which
the chatterbox /sanctify command shares.

=cut

sub route {
  my ($self, $REQUEST, $extra) = @_;
  my $method = lc($REQUEST->request_method());

  my %routes = (
    'status' => 'status',
    'give'   => 'give',
  );

  if (exists $routes{$extra}) {
    my $handler = $routes{$extra};
    return $self->$handler($REQUEST);
  }

  return [$self->HTTP_NOT_FOUND, { error => 'Unknown route' }];
}

# GET /api/sanctify/status - Get user's sanctify eligibility
sub status {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;

  if ($APP->isGuest($user)) {
    return [$self->HTTP_OK, {
      success => 0,
      error => 'You must be logged in to sanctify users.'
    }];
  }

  my $USER = $user->NODEDATA;
  my $VARS = $user->VARS;
  my $level = $APP->getLevel($USER);
  my $is_editor = $APP->isEditor($USER);

  my $min_level = $Everything::Application::SANCTIFY_MIN_LEVEL;
  my $sanctify_amount = $Everything::Application::SANCTIFY_AMOUNT;

  my $can_sanctify = 1;
  my $reason = '';

  if ($VARS->{GPoptout}) {
    $can_sanctify = 0;
    $reason = 'You have opted out of the GP system.';
  } elsif ($level < $min_level && !$is_editor) {
    $can_sanctify = 0;
    $reason = "You must be at least Level $min_level to sanctify users.";
  } elsif ($USER->{GP} < $sanctify_amount) {
    $can_sanctify = 0;
    $reason = "You need at least $sanctify_amount GP to sanctify a user.";
  }

  return [$self->HTTP_OK, {
    success => 1,
    canSanctify => $can_sanctify ? \1 : \0,
    reason => $reason,
    gp => int($USER->{GP} || 0),
    level => $level,
    sanctifyAmount => $sanctify_amount,
    minLevel => $min_level,
    gpOptOut => $VARS->{GPoptout} ? \1 : \0,
  }];
}

# POST /api/sanctify/give - Sanctify another user (gift 10 GP)
sub give {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP = $self->APP;
  my $DB = $self->DB;

  if ($APP->isGuest($user)) {
    return [$self->HTTP_OK, { success => 0, error => 'You must be logged in.' }];
  }

  my $USER = $user->NODEDATA;

  my $data = $REQUEST->JSON_POSTDATA;
  my $recipient_name = $data->{recipient};
  my $anonymous = $data->{anonymous} ? 1 : 0;

  unless ($recipient_name) {
    return [$self->HTTP_OK, { success => 0, error => 'You must specify a recipient.' }];
  }

  my $recipient = $DB->getNode($recipient_name, 'user');
  unless ($recipient) {
    return [$self->HTTP_OK, { success => 0, error => "User '$recipient_name' not found." }];
  }

  # The rules, the transfer, the log line and the message live in Application::sanctify_user
  my $result = $APP->sanctify_user($USER, $recipient, { anonymous => $anonymous });
  return [$self->HTTP_OK, { success => 0, error => $result->{error} }] unless $result->{success};

  $recipient = $result->{recipient};
  my $fresh = $DB->getNodeById($USER->{node_id}, 'force');

  return [$self->HTTP_OK, {
    success => 1,
    message => "You have sanctified $recipient->{title} with $result->{amount} GP!",
    newGP => int($fresh->{GP} || 0),
    recipientSanctity => int($recipient->{sanctity}),
  }];
}

# Spends from the member's own balances: one at a time, from fresh values
around [qw(give)] => \&Everything::API::one_spend_at_a_time;

__PACKAGE__->meta->make_immutable;

1;
