#!/usr/bin/perl -w

# Everything::Globals and Everything::HTTP give a class the shared services and the status codes as its
# own methods, whatever kind of class it is (#4178).

use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';

use File::Temp qw(tempdir);
use Test::More;
use Everything;
use Everything::API;
use Everything::Page;

{ package Plain; use Everything::Globals; use Everything::HTTP; sub new { return bless {}, shift } sub say_so { my ($self) = @_; $self->devLog('from here'); return __LINE__ } }
{ package Tidied; use Moose; use namespace::autoclean; use Everything::Globals; use Everything::HTTP; __PACKAGE__->meta->make_immutable; }
{ package Under; use Moose; extends 'Tidied'; }

initEverything 'everything';

for my $class (qw(Plain Tidied Under Everything::API Everything::Page)) {
    my $it = $class->new;
    is($it->DB,   $DB,               "$class: the database");
    is($it->APP,  $APP,              '  the application');
    is($it->CONF, $Everything::CONF, '  the configuration');
    is_deeply([ map { $it->$_ } qw(HTTP_OK HTTP_FOUND HTTP_NOT_FOUND) ], [ 200, 302, 404 ], '  and the status codes');
}

{
    local $Everything::DB = bless {}, 'Everything::NodeBase';
    is(Plain->new->DB, $Everything::DB, 'the services are looked up each time');
}

SKIP: {
    skip 'devLog only writes in development', 1 unless $Everything::CONF->is_development;
    local $ENV{E2_DEV_LOG} = tempdir(CLEANUP => 1) . '/log';
    my $line = Plain->new->say_so;
    open my $log, '<', $ENV{E2_DEV_LOG} or die $!;
    like(do { local $/; <$log> }, qr/Plain:$line - from here/, 'the log says where it was written from');
}

done_testing;
