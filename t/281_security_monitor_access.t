#!/usr/bin/perl -w
# Security Monitor is an editor page: an oppressor_superdoc since 2012 (#4874).
# Editors and admins get the log; members get the restricted-page error.
# Failed sign-ins (the address tried, against an account) stay admin-only, in the
# category list and when asked for directly. Plants one failed sign-in row and
# removes it.
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "/var/libraries/lib/perl5";
use lib "$FindBin::Bin/lib";

use Test::More;
use Everything;
use Everything::Page::security_monitor;
use Everything::SecurityLog qw(SECLOG_FAILED_SIGNIN SECLOG_PASSWORD_RESET);

initEverything('development-docker');
ok($DB,  'Database connection established');
ok($APP, 'Application object created');

# A real blessed user and the request methods the page reads.
package RealUserRequest {
    sub new { my ($class, %args) = @_; return bless \%args, $class }
    sub user  { return $_[0]->{user} }
    sub node  { return $_[0]->{node} }
    sub param { my ($self, $name) = @_; return ($self->{params} || {})->{$name} }
}

my $page_node = $APP->node_by_id($DB->getNode('Security Monitor', 'oppressor_superdoc')->{node_id});
ok($page_node, 'Security Monitor is an oppressor_superdoc');

my %user = map { $_ => $APP->node_by_id($DB->getNode($_, 'user')->{node_id}) } qw(normaluser1 genericeditor root);
ok(!$user{normaluser1}->is_editor, 'normaluser1 is a member');
ok($user{genericeditor}->is_editor && !$user{genericeditor}->is_admin, 'genericeditor is an editor, not an admin');
ok($user{root}->is_admin, 'root is an admin');

# Plant one failed sign-in (against normaluser1) and one password reset, so both
# categories have entries.
my $max_before = $DB->sqlSelect('COALESCE(MAX(seclog_id), 0)', 'seclog') || 0;
ok($APP->record_failed_signin($DB->getNode('normaluser1', 'user'), '192.0.2.44'), 'planted a failed sign-in');
$APP->securityLog(SECLOG_PASSWORD_RESET, $DB->getNode('normaluser1', 'user'), 'planted for t/281');

my $page = Everything::Page::security_monitor->new;
my $view = sub {
    my ($who, %params) = @_;
    return $page->buildReactData(RealUserRequest->new(user => $user{$who}, node => $page_node, params => \%params));
};
my $ids = sub { return { map { $_->{id} => 1 } @{ $_[0]->{categories} || [] } } };

subtest 'a member is turned away' => sub {
    my $r = $view->('normaluser1');
    like($r->{error}, qr/restricted to editors/, 'restricted-page error');
    ok(!$r->{categories}, 'no categories');
};

subtest 'an editor sees the log, without failed sign-ins' => sub {
    my $r = $view->('genericeditor');
    ok(!$r->{error}, 'no error');
    my $cats = $ids->($r);
    ok($cats->{ SECLOG_PASSWORD_RESET() }, 'password resets listed');
    ok(!$cats->{ SECLOG_FAILED_SIGNIN() }, 'failed sign-ins not listed');

    my $resets = $view->('genericeditor', sectype => SECLOG_PASSWORD_RESET());
    ok(scalar @{ $resets->{entries} || [] }, 'an editor can open a category');

    my $signins = $view->('genericeditor', sectype => SECLOG_FAILED_SIGNIN());
    ok(!exists $signins->{entries}, 'asking for failed sign-ins directly returns no entries');
    unlike(JSON->new->encode($signins), qr/192\.0\.2\.44/, 'and never the address');
};

subtest 'an admin sees failed sign-ins' => sub {
    my $r = $view->('root');
    ok($ids->($r)->{ SECLOG_FAILED_SIGNIN() }, 'failed sign-ins listed');
    my $signins = $view->('root', sectype => SECLOG_FAILED_SIGNIN());
    ok((grep { ($_->{details} || '') =~ /192\.0\.2\.44/ } @{ $signins->{entries} || [] }),
       'the planted entry is there');
};

$DB->sqlDelete('seclog', 'seclog_id > ' . int($max_before)
    . ' AND seclog_event IN (' . SECLOG_FAILED_SIGNIN() . ',' . SECLOG_PASSWORD_RESET() . ')'
    . " AND seclog_details IN ('192.0.2.44', 'planted for t/281')");
is($DB->sqlSelect('COUNT(*)', 'seclog', "seclog_details IN ('192.0.2.44', 'planted for t/281')"), 0,
   'planted rows removed');

done_testing;
