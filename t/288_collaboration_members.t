#!/usr/bin/perl -w

use strict;
use warnings;

## no critic (ValuesAndExpressions ProhibitMagicNumbers)

# Collaboration members (#4631). A collaboration is a group: its nodetype extends usergroup and
# leaves grouptable blank, so it inherits usergroup's nodegroup table. Adding a member through
# the API must put them in the group, and a member who isn't staff can then work on it.

use FindBin;
use lib "$FindBin::Bin/../ecore";
use lib "$FindBin::Bin/lib";
use lib "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::API::collaborations;
use MockRequest;

$SIG{__WARN__} = sub {
    my $w = shift;
    warn $w unless $w =~ /Could not open log/ || $w =~ /Use of uninitialized value/;
};

initEverything('development-docker');

my $APP = $Everything::APP;
my $DB  = $APP->{db};
my $api = Everything::API::collaborations->new();

# --- A blank grouptable inherits the parent's, stored as '' or as NULL ---
{
    my $usergroup = $DB->getType('usergroup');
    is($usergroup->{grouptable}, 'nodegroup', 'usergroup keeps its members in nodegroup');

    for my $case ([ 'NULL', undef ], [ "''", '' ]) {
        my ($label, $value) = @$case;
        my $derived = $DB->deriveType({
            title            => "derived test type ($label)",
            node_id          => -999,
            extends_nodetype => $usergroup->{node_id},
            sqltable         => '',
            grouptable       => $value,
        });
        is($derived->{grouptable}, 'nodegroup', "a grouptable stored as $label inherits the parent's");
    }

    my $own = $DB->deriveType({
        title            => 'derived test type (own)',
        node_id          => -998,
        extends_nodetype => $usergroup->{node_id},
        sqltable         => '',
        grouptable       => 'othergroup',
    });
    is($own->{grouptable}, 'othergroup', 'a type with its own grouptable keeps it');

    my $collab_type = $DB->getType('collaboration');
    is($collab_type->{grouptable}, 'nodegroup', 'collaboration is a group (inherits nodegroup)');
    ok($DB->isGroup($collab_type), 'isGroup is true for collaboration');
}

# --- Adding and removing a member through the API ---
{
    my $root   = $DB->getNode('root', 'user');
    my $member = $DB->getNode('normaluser1', 'user');
    my $other  = $DB->getNode('normaluser2', 'user');

    my $cid = $DB->insertNode('Collaboration Members Test ' . time(), $DB->getType('collaboration'), $root, {});
    ok($cid, 'created a collaboration');

    my $admin = sub {
        MockRequest->new(
            node_id => $root->{node_id}, title => 'root', nodedata => $root,
            is_admin_flag => 1, is_editor_flag => 1, is_guest_flag => 0,
            request_method => 'POST', postdata => shift,
        );
    };
    my $access = sub {
        my ($user) = @_;
        my $collab = $APP->node_by_id($cid);
        return $collab->can_access($APP->node_by_id($user->{node_id}));
    };

    ok(!$access->($member), 'before: normaluser1 cannot work on the collaboration');

    my ($status, $resp) = @{ $api->addmember($admin->({ name => 'normaluser1' }), $cid) };
    is($status, $api->HTTP_OK, 'addmember returns HTTP_OK');
    ok($resp->{success}, 'addmember reports success');
    is_deeply([ map { $_->{title} } @{ $resp->{members} } ], ['normaluser1'], 'the response lists the new member');

    my $rows = $DB->{dbh}->selectcol_arrayref('SELECT node_id FROM nodegroup WHERE nodegroup_id = ?', undef, $cid);
    is_deeply($rows, [ $member->{node_id} ], 'the member is stored in nodegroup');

    my $fresh = $DB->getNodeById($cid, 'force');
    is_deeply($fresh->{group}, [ $member->{node_id} ], 'a fresh load of the collaboration has the member');

    ok($access->($member), 'after: normaluser1 can work on the collaboration');
    ok(!$access->($other), 'normaluser2, not a member, still cannot');

    # The member saves an edit: it must really be written, not just reported as saved
    my $as = sub {
        my ($user, $postdata) = @_;
        MockRequest->new(
            node_id => $user->{node_id}, title => $user->{title}, nodedata => $user,
            is_admin_flag => 0, is_editor_flag => 0, is_guest_flag => 0,
            request_method => 'POST', postdata => $postdata,
        );
    };
    my $text = '<p>A member wrote this, ' . time() . '</p>';
    my ($ss, $sresp) = @{ $api->save($as->($member, { doctext => $text }), $cid) };
    ok($sresp->{success}, 'the member\'s save reports success');
    my $stored = $DB->sqlSelect('doctext', 'document', "document_id=$cid");
    is($stored, $text, 'the member\'s text is stored');
    is($DB->getNodeById($cid, 'force')->{lockedby_user}, $member->{node_id}, 'the member holds the lock');

    my ($os, $oresp) = @{ $api->save($as->($other, { doctext => '<p>not a member</p>' }), $cid) };
    ok(!$oresp->{success}, 'a non-member\'s save is refused');
    is($DB->sqlSelect('doctext', 'document', "document_id=$cid"), $text, '... and changes nothing');

    my ($dstatus, $dresp) = @{ $api->addmember($admin->({ name => 'normaluser1' }), $cid) };
    ok(!$dresp->{success}, 'adding the same member twice is refused');
    like($dresp->{error}, qr/already a member/, '... as already a member');

    my ($rstatus, $rresp) = @{ $api->removemember($admin->({ node_id => $member->{node_id} }), $cid) };
    ok($rresp->{success}, 'removemember reports success');
    is_deeply($rresp->{members}, [], 'no members left');
    ok(!$access->($member), 'after removal: normaluser1 can no longer work on it');

    $DB->nukeNode($DB->getNodeById($cid, 'force'), -1);
}

done_testing();
