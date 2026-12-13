#!/usr/bin/perl
# A nodetype page lists who its permissions name: the group (or user), its members, and whether
# the value is inherited from the parent type (#4762).
#
# The page used to read the group's members off a blessed node, where they aren't, so every
# readers / writers / deleters list came out empty.
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5);
use Test::More;
use JSON;
use URI::Escape qw(uri_escape_utf8);
use Everything;

initEverything 'everything';

my $app = eval { do '/var/everything/app.psgi' };
plan skip_all => "app.psgi unavailable: $@" unless ref $app eq 'CODE';
require Plack::Test;
require HTTP::Request::Common;
my $test = Plack::Test->create($app);

my $root   = $DB->getNode( 'root', 'user' );
my $cookie = $Everything::CONF->cookiepass . '=' . uri_escape_utf8("$root->{title}|$root->{passwd}");

sub page_of {
    my ($type_id) = @_;
    my $res = $test->request( HTTP::Request::Common::GET( "/api/pagestate?node_id=$type_id", Cookie => $cookie ) );
    my $json = eval { JSON->new->decode( $res->content ) } || {};
    return $json->{contentData}{nodetype};
}

# The value stored in the nodetype table. A cached nodetype has been derived, so its -1s are
# already replaced with the parent's values (#4874).
sub stored {
    my ( $type_id, $field ) = @_;
    return $DB->sqlSelect( $field, 'nodetype', 'nodetype_id=' . int $type_id ) // 0;
}

# What the page should say for a field, worked out independently from the database.
sub expected {
    my ( $type, $field ) = @_;
    my $raw       = stored( $type->{node_id}, $field );
    my $inherited = $raw eq '-1' ? 1 : 0;
    my $value     = $inherited ? ( $DB->getType( $type->{node_id} )->{$field} // 0 ) : $raw;
    my $group     = $value > 0 ? $DB->getNodeById($value) : undef;
    $group = undef unless $group && ref $group->{type} eq 'HASH';
    return {
        inherited => $inherited,
        group     => $group ? int $group->{node_id} : undef,
        members   => [ $group ? map { int } @{ $group->{group} || [] } : () ],
    };
}

my %field_name = ( readers_user => 'readers', writers_user => 'writers', deleters_user => 'deleters' );

# Every nodetype: each permission names the group the permission checks use, with its members.
my $types = $DB->{dbh}->selectcol_arrayref('SELECT nodetype_id FROM nodetype ORDER BY nodetype_id');
my $checked = 0;
for my $type_id (@$types) {
    my $type = $DB->getNodeById($type_id) or next;
    my $page = page_of($type_id) or next;
    for my $field ( sort keys %field_name ) {
        my $got  = $page->{ $field_name{$field} };
        $got = {} unless ref $got eq 'HASH';
        my $want = expected( $type, $field );
        is_deeply(
            {
                inherited => $got->{inherited} ? 1 : 0,
                group     => $got->{group} ? $got->{group}{node_id} : undef,
                members   => [ map { $_->{node_id} } @{ $got->{members} || [] } ],
            },
            $want,
            "$type->{title}: $field_name{$field}"
        );
        $checked++;
    }
}
cmp_ok( $checked, '>', 30, "checked the permissions of every nodetype ($checked fields)" );

# Specific cases, so the sweep above can't pass by both sides being empty.
my $oppressor = page_of( $DB->getType('oppressor_superdoc')->{node_id} );
$oppressor = {} unless ref $oppressor eq "HASH"; $_ = {} for grep { ref ne "HASH" } @{$oppressor}{qw(readers writers deleters)};
is( $oppressor->{readers}{group}{title}, 'Content Editors', 'oppressor_superdoc readers are Content Editors' );
is( $oppressor->{readers}{group}{type}, 'usergroup', 'shown as a usergroup' );
cmp_ok( scalar @{ $oppressor->{readers}{members} }, '>', 0, 'with its members listed' );
ok( ( grep { $_->{title} && $_->{type} } @{ $oppressor->{readers}{members} } ) == @{ $oppressor->{readers}{members} },
    'each member has a title and a type' );
ok( !$oppressor->{readers}{inherited}, 'not inherited' );

my $schema_type = $DB->getType('schema');
SKIP: {
    skip 'schema readers are not inherited here', 3 unless stored( $schema_type->{node_id}, 'readers_user' ) eq '-1';
    my $schema = page_of( $schema_type->{node_id} );
    ok( $schema->{readers}{inherited}, 'schema readers (-1) are marked inherited' );
    is( $schema->{readers}{group} && $schema->{readers}{group}{node_id}, $schema_type->{readers_user} > 0 ? int $schema_type->{readers_user} : undef,
        "and name the parent type's readers" );
    is( $schema->{writers}{group}{title}, 'gods', 'its own writers are gods' );
}

# Every view says the same: getType caches the derived type after the first, which used to drop
# "inherited" from later views on the same worker (#4874).
my ($inheriting) = $DB->sqlSelect( 'nodetype_id', 'nodetype', "readers_user='-1'", 'ORDER BY nodetype_id LIMIT 1' );
SKIP: {
    skip 'no nodetype inherits its readers here', 2 unless $inheriting;
    $DB->getType($inheriting);    # derive and cache it, as other requests on the worker would
    my @views = map { page_of($inheriting) } 1 .. 2;
    ok( $views[0] && $views[0]{readers}{inherited}, 'an inheriting type says so' );
    ok( $views[1] && $views[1]{readers}{inherited}, '... and still says so on the next view' );
}

my $setting = $DB->getNodeById( $DB->getType('setting')->{node_id} );
SKIP: {
    skip 'setting deleters point at a live node here', 2 if $setting->{deleters_user} <= 0 || $DB->getNodeById( $setting->{deleters_user} );
    my $page = page_of( $setting->{node_id} );
    is( $page->{deleters}{group}, undef, 'a permission naming a node that no longer exists shows no one' );
    is_deeply( $page->{deleters}{members}, [], 'and no members' );
}

done_testing();
