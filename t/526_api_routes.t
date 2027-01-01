#!/usr/bin/perl
#
# How an API address finds its handler (Everything::API's routes), and that the list of all of them the
# client's tests compare its calls with is current (react/apiCalls.test.js, tests/fixtures/api-routes.json).
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);

use Test::More;
use JSON;
use Object::Pad;
use Everything;
use Everything::API;
use Everything::APIRouter;
use Everything::Guard ();
use MockRequest;

initEverything 'everything';

class TestAPI::shop :isa(Everything::API) {
  sub routes {
    return {
      'GET /'                    => 'list',
      'POST /'                   => 'create',
      'GET /:id'                 => 'one',
      'DELETE /:id'              => 'remove',
      'GET /open'                => 'whats_open',
      'GET /:name'               => 'by_name',
      'GET /:id/reviews/:review' => 'review',
      'PUT /:shop_id/owner/:id'  => 'give',
      'GET /lookup/:type/*title' => 'lookup',
    };
  }
  sub _said { my ($what, $self, $REQUEST, @given) = @_; return [ 200, { did => $what, given => \@given } ] }
  no strict 'refs';
  for my $name (qw(list create one remove whats_open by_name review give lookup)) { *{$name} = sub { return _said($name, @_) } }
}

my $shop = TestAPI::shop->new;
my $ask = sub {
  my ($method, $path) = @_;
  my $r = $shop->route(MockRequest->new(request_method => $method), $path);
  return $r->[1] ? ($r->[1]{did} ? join(' ', $r->[1]{did}, @{ $r->[1]{given} }) : $r->[1]{error}) : $r->[0];
};

subtest 'an address and a method' => sub {
  is($ask->(@{ $_->[0] }), $_->[1], join(' ', @{ $_->[0] })) for
    [ [ GET    => '' ],                    'list' ],
    [ [ POST   => '' ],                    'create' ],
    [ [ GET    => '12' ],                  'one 12' ],
    [ [ DELETE => '12' ],                  'remove 12' ],
    [ [ delete => '12' ],                  'remove 12' ],
    [ [ GET    => 'open' ],                'whats_open' ],
    [ [ GET    => 'opened' ],              'by_name opened' ],
    [ [ GET    => '12a' ],                 'by_name 12a' ],
    [ [ GET    => '12/reviews/best' ],     'review 12 best' ],
    [ [ PUT    => '3/owner/4' ],           'give 3 4' ],
    [ [ GET    => 'lookup/user/a/b?' ],    'lookup user a/b?' ],
    [ [ GET    => "lookup/user/caf\x{e9}" ], "lookup user caf\x{e9}" ];
};

subtest 'neither' => sub {
  is($ask->(PUT => '12'), 'This only answers DELETE or GET', 'a method it has no handler for: says which it has');
  is($ask->(POST => 'open'), 'This only answers GET', '  for the address that was meant, whatever else would fit');
  is($ask->(GET => $_), 405, "'$_' is no address") for '12/reviews', '12/', 'a/reviews/best', '3/owner/x', 'lookup/user/';
};

subtest 'a table that is wrong is found when the class is loaded' => sub {
  my $n = 0;
  my $table = sub {
    my ($routes) = @_;
    my $name = 'TestAPI::wrong' . $n++;
    eval "class $name :isa(TestAPI::shop) { sub routes { return \$routes } } 1" or die $@;    ## no critic (ProhibitStringyEval)
    return eval { $name->new; 1 } ? 'fine' : $@;
  };
  is($table->({ 'GET /' => 'list' }), 'fine', 'a right one');
  like($table->({ 'GET /' => 'nothing' }), qr/no 'nothing' for 'GET \/'/, 'no such handler');
  like($table->({ '/' => 'list' }), qr/isn't a method and a path/, 'no method');
  like($table->({ 'GET|POST /' => 'list' }), qr/isn't a method and a path/, 'two in one');
  like($table->({ 'GET /:id' => 'one', 'GET /:shop_id' => 'list' }), qr/is there twice/, 'one address twice');
};

my $modules = Everything::APIRouter->new->CONTROLLER_TABLE;
subtest 'every module' => sub {
  cmp_ok(scalar keys %$modules, '>', 150, 'they all load');
  my @silent = grep { !@{ $modules->{$_}->route_table } } sort keys %$modules;
  is_deeply(\@silent, [], '  and answer something');

  my (@internal, @reading);
  for my $module (sort keys %$modules) {
    for my $route (@{ $modules->{$module}->route_table }) {
      my ($method, $path, $handler) = @$route;
      push @internal, "$module: $handler" if $handler =~ /\A_/;
      push @reading, "$method /api/$module/$path" if $method eq 'GET' && $path =~ m{(?:\A|/)action/};
    }
  }
  is_deeply(\@internal, [], 'with handlers that are made to be called from outside');
  is_deeply(\@reading, [], 'and an action is never a GET');
};

subtest 'the list the client is checked against' => sub {
  my %is;
  for my $module (keys %$modules) {
    push @{ $is{ "/api/$module" . (length $_->[1] ? "/$_->[1]" : '') } }, $_->[0] for @{ $modules->{$module}->route_table };
  }
  $_ = join ' ', @$_ for values %is;
  open my $fh, '<', '/var/everything/tests/fixtures/api-routes.json' or die "api-routes.json: $!";
  my $listed = decode_json(do { local $/ = undef; <$fh> });
  is_deeply($listed, \%is, 'is current') or diag 'Make it again: perl tools/api-routes.pl --json, into tests/fixtures/api-routes.json';
};

done_testing;
