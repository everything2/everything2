#!/usr/bin/perl -w

use strict;
use lib qw(/var/everything/ecore);
use Test::More;
use Everything;

initEverything 'everything';

unless($Everything::CONF->is_development)
{
	plan skip_all => "Not in the development environment";
	exit;
}

# Everything::Dates: the database's dates, and what they're turned into

# Special case: zero-date guard returns 0
is(Everything::Dates->epoch("0000-00-00 00:00:00"), 0, "zero-date -> 0");

# Epoch boundary
is(Everything::Dates->epoch("1970-01-01 00:00:00"), 0, "unix epoch start -> 0");

#jaybonci
is(Everything::Dates->epoch("2000-03-21 17:04:34"), 953658274, "known UTC date -> epoch (jaybonci)");
#oolong
is(Everything::Dates->epoch("2001-04-14 23:28:51"), 987290931, "known UTC date -> epoch (oolong)");

# Leading-zero month/day/hour components parse numerically (no octal trap)
is(Everything::Dates->epoch("2020-01-05 08:09:07"), 1578211747, "leading-zero components -> epoch");

is(Everything::Dates->stored(1578211747), '2020-01-05 08:09:07', 'and the other way round');
is(Everything::Dates->stored(0), '1970-01-01 00:00:00', '... from the start');

is(Everything::Dates->iso('2020-01-05 08:09:07'), '2020-01-05T08:09:07Z', 'as ISO 8601');
is(Everything::Dates->iso(undef), undef, '... without a date');
is(Everything::Dates->iso_if_known('2020-01-05 08:09:07'), '2020-01-05T08:09:07Z', 'one that is known');

subtest 'in words' => sub {
  my $when = 1700000000;
  my $words = sub { return Everything::Dates->in_words($when, @_) };
  my %own = (localTimeUse => 1);
  is($words->(), 'Tuesday, November 14, 2023 at 22:13:20', "the server's time");
  is($words->({ localTimeOffset => 3600, localTimeDST => 1 }), $words->(), '... unless they use their own');
  is($words->({ %own, localTimeOffset => -5 * 3600 }), 'Tuesday, November 14, 2023 at 17:13:20', 'their own');
  is($words->({ %own, localTimeOffset => 3600, localTimeDST => 1 }), 'Wednesday, November 15, 2023 at 0:13:20', '... with an hour more in summer');
  is($words->({ localTime12hr => 1 }), 'Tuesday, November 14, 2023 at 10:13:20 PM', 'AM and PM');
  is($words->({ %own, localTime12hr => 1, localTimeOffset => 2 * 3600 }), 'Wednesday, November 15, 2023 at 12:13:20 AM', '... just after midnight');
  is($words->({ %own, localTime12hr => 1, localTimeOffset => -10 * 3600 }), 'Tuesday, November 14, 2023 at 12:13:20 PM', '... just after noon');
};

done_testing();
