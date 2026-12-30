#!/usr/bin/perl -w

use strict;
use lib qw(/var/everything/ecore);
use FindBin;
use lib "$FindBin::Bin/lib";
use Test::More;
use TestSeed;
use Everything;

initEverything 'everything';
unless($Everything::CONF->is_development)
{
	plan skip_all => "Not in the development environment";
	exit;
}

# A message sent from the chat box, or by a site account, is one line
my ($from, $to) = map { $APP->get_blessed_node(TestSeed::make_user($DB, $APP, label => $_)) } qw(space_from space_to);
my $arrives = sub {
  my ($text) = @_;
  my $result = $from->send_message($to, $text);
  return $result->{error} unless $result->{success};
  return $DB->sqlSelect('msgtext', 'message', 'for_user=' . $to->node_id, 'ORDER BY message_id DESC LIMIT 1');
};

is($arrives->(" testing\nhere"), 'testing here', 'a line break is a space');
is($arrives->(' test  message '), 'test message', 'spaces together are one, and none at the ends');
is($arrives->(' hello '), 'hello', '... nor around one word');
is($arrives->('1234'), '1234', 'a number is left alone');
is($arrives->("     \n     "), 'Message only contains whitespace', 'only spaces are not a message');

$DB->sqlDelete('message', 'for_user=' . $to->node_id);
$DB->sqlDelete('message_outbox', 'author_user=' . $from->node_id);
TestSeed::cleanup($DB);

done_testing();
