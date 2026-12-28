use Object::Pad;

class Everything::Node::notification :isa(Everything::Node::document);

use Everything::Notifications ();
use JSON ();

=head1 NAME

Everything::Node::notification - a kind of notification, such as "newcomment", which members turn on in their settings

=head1 DESCRIPTION

There are two ways to send one. C<send_to> is for one person. C<announce> is for everybody who has that kind turned on,
and is one row in C<notified> whose user is the kind itself. C<$about> is what its text is written from: see
L<Everything::Notifications>, which has the text of each.

Whether somebody has it turned on is C<wants_notification> in L<Everything::Node::user>, and what they're shown is
C<notifications> there. C<announce> needn't ask, but C<send_to> doesn't check.

=cut

sub send_to
{
  my ($self, $user_id, $about) = @_;
  $self->DB->sqlInsert('notified', { notification_id => $self->node_id, user_id => $user_id,
    args => JSON::to_json($about), -notified_time => 'now()' });
  return 1;
}

# By the notification's name: a class method
sub announce
{
  my ($class, $name, $about) = @_;
  my $notification = $class->APP->node_by_name($name, 'notification') or return 0;
  return $notification->send_to($notification->node_id, $about);
}

# Some are only for editors, or for chanops
sub may_be_seen_by
{
  my ($self, $user) = @_;
  my $what = $self->NODEDATA->{description} // '';
  return 0 if $what =~ /node note|new user|(?:blanks|removes) a writeup|review of a draft/ && !$user->is_editor;
  return 0 if $what =~ /chanop/ && !$user->in_group('chanops');
  return 1;
}

# What it says about $about. Undef if that's no longer so (the writeup is gone, say), or if nothing writes this kind.
sub text
{
  my ($self, $about) = @_;
  my $name = lc($self->title =~ s/[\s\-]/_/gr);    # "draft for review" is draft_for_review
  my @with = ($self->DB, $self->APP, $about);

  my $write = Everything::Notifications->can($name);
  if (!$write) {
    $self->devLog("ERROR: Notification '" . $self->title . "' (expected: $name) has no function in Everything::Notifications");
    return;
  }

  my $still_so = Everything::Notifications->can("${name}_is_valid");
  return if $still_so && !$still_so->(@with);
  return $write->(@with);
}

1;
