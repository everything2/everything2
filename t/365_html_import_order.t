#!/usr/bin/perl -w
#
# Loading Everything::HTML first loads the Page modules before HTML has set up its exports. A
# page that asks for one by name then ("use Everything::HTML qw(...)") makes Perl warn that the
# import does nothing, which a later Perl will make an error (#4222).
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use Everything;
use Everything::HTML;

my $out = qx{$^X -I/var/everything/ecore -I/var/libraries/lib/perl5 -we 'use Everything::HTML; print "loaded\\n"' 2>&1};
like($out, qr/^loaded$/m, 'Everything::HTML loads first');
is_deeply([ grep { /import/ } split /\n/, $out ], [], 'with no warning about imports');

# In the order the app loads them, the page still has the function it uses
ok(Everything::Page::node_forbiddance->can('parseLinks'), 'Node Forbiddance can link its reasons');

done_testing();
