package Everything::Mail;

use strict;
use warnings;
use JSON ();
use Paws;
use Time::HiRes ();
use Everything::Globals;

=head1 NAME

Everything::Mail - the email the site sends

=head1 SYNOPSIS

  my $mail = Everything::Mail->from_template('Welcome to Everything2', { name => $name, link => $link, servername => $host });
  Everything::Mail->send($address, $mail);

=head1 DESCRIPTION

An email is C<{ subject =E<gt> ..., body =E<gt> ... }>, and the body is HTML. Amazon SES sends it.

Development sends nothing. Each email is a JSON file in C<$SPOOL> there, which F<tools/test-password-reset.pl --sent>
shows, and the browser tests follow the links from it.

=cut

our $SPOOL = '/tmp/e2-dev-mail';
my $spooled = 0;

=head1 METHODS

=head2 from_template($title, \%values)

The email a mail node has the words of, with its placeholders filled in, or nothing if there's no such node. In the
template a placeholder is C<«key»>, C<&#171;key&#187;>, C<E<lt>keyE<gt>> or C<&lt;key&gt;>.

=cut

sub from_template
{
  my ($class, $title, $values) = @_;
  my $template = $class->DB->getNode($title, 'mail') or return;
  my $body = $template->{doctext} // '';
  foreach my $key (keys %{ $values || {} })
  {
    my $value = $values->{$key} // '';
    $body =~ s/(?:\x{AB}|&#171;|&lt;|<)\Q$key\E(?:\x{BB}|&#187;|&gt;|>)/$value/g;
  }
  return { subject => $template->{title}, body => $body };
}

=head2 send($address, $mail)

Returns true if it was sent. If it wasn't, that's a warning, which is reported as the others are, and never says to
whom it was.

=cut

sub send    ## no critic (ProhibitBuiltinHomonyms)
{
  my ($class, $address, $mail) = @_;
  return $class->_spool($address, $mail) if $class->CONF->environment eq 'development';

  my ($sent, $error);
  {
    local $SIG{__DIE__} = 'DEFAULT';    # what goes wrong inside is reported once, below
    local $@ = undef;
    $sent = eval { $class->_ses->SendEmail(
      Source      => $class->CONF->mail_from,
      Destination => { ToAddresses => [$address] },
      Message     => {
        Subject => { Charset => 'UTF-8', Data => $mail->{subject} },
        Body    => { Html => { Charset => 'UTF-8', Data => $mail->{body} } },
      },
    ) };
    $error = $@;
  }
  return $sent->MessageId || 1 if $sent;

  $error =~ s/[^\s<>"']+@[^\s<>"']+/(address)/g;
  warn "Could not send the email '$mail->{subject}': $error\n";
  return;
}

sub _ses
{
  my ($class) = @_;
  return Paws->service('SES', region => $class->CONF->current_region);
}

sub _spool
{
  my ($class, $address, $mail) = @_;
  my $done = eval {
    mkdir $SPOOL unless -d $SPOOL;
    my $file = sprintf '%s/%d.%06d-%d-%d.json', $SPOOL, Time::HiRes::gettimeofday(), $$, ++$spooled;
    open my $out, '>:raw', $file or die "$file: $!\n";
    print {$out} JSON::encode_json({ to => [$address // ''], subject => $mail->{subject} // '', body => $mail->{body} // '', sent => time });
    close $out or die "$file: $!\n";
    1;
  };
  $class->devLog($done ? "Kept the email '$mail->{subject}' in $SPOOL" : "Could not keep the email '$mail->{subject}': $@");
  return $done;
}

1;
