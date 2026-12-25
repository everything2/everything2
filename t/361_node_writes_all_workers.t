#!/usr/bin/perl -w
#
# Three more changes that must reach every worker's cached copy of the node: an admin changing a
# node's type, an editor reordering an e2node's writeups, and an account lock taking the member's
# drafts out of review. As in t/242, "another worker" is a second NodeBase with its own cache,
# warmed before the change and starting a new request after it.
#
use strict;
use warnings;
use lib qw(/var/everything/ecore /var/libraries/lib/perl5 /var/everything/t/lib);
use Test::More;
use Everything;
use Everything::API::admin;
use Everything::API::e2node;
use Everything::API::nodetype_changer;
use MockRequest;
use TestSeed;

initEverything 'everything';
my $DB  = $Everything::DB;
my $APP = $Everything::APP;

my @planted;
END {
    for my $id (reverse @planted) {
        $DB->sqlDelete('nodegroup', "nodegroup_id=$id");
        if (my $n = $DB->getNodeById($id, 'force')) { $DB->nukeNode($n, -1, 1) }
        $DB->sqlDelete($_, "${_}_id=$id") for qw(document draft writeup);
        $DB->sqlDelete('tomb', "node_id=$id");
    }
    TestSeed::cleanup($DB);
}

my $root   = $DB->getNode('root', 'user');
my $author = TestSeed::make_user($DB, $APP, label => 'writes');
my $other  = Everything::NodeBase->new;
ok($other && $other->{cache} != $DB->{cache}, 'a second worker with its own cache');

sub plant {
    my ($title, $type, $data) = @_;
    my $id = $DB->insertNode("$title $$", $type, $root,
        { author_user => $author->{node_id}, %{ $data || {} } }, 'skip maintenance');
    push @planted, $id;
    return $id;
}
sub request {
    my ($data) = @_;
    $DB->{cache}->resetCache;
    return MockRequest->new(node_id => $root->{node_id}, title => 'root', nodedata => $root,
        is_admin_flag => 1, is_editor_flag => 1, is_guest_flag => 0, request_method => 'POST', postdata => $data);
}
sub other_next_request { $other->{cache}->resetCache; return $other->getNodeById($_[0]) }
sub here_next_request  { $DB->{cache}->resetCache;    return $DB->getNodeById($_[0]) }

subtest "changing a node's type" => sub {
    my $id = plant('Worker cache type change', 'document', { doctext => 'text' });
    is(other_next_request($id)->{type}{title}, 'document', 'the other worker has it as a document');
    is(here_next_request($id)->{type}{title}, 'document', 'and so does this one');

    my $superdoc = $DB->getType('superdoc')->{node_id};
    my $res = Everything::API::nodetype_changer->new->change_type(request({ change_id => $id, new_nodetype => $superdoc }))->[1];
    ok($res->{success}, 'an admin makes it a superdoc');
    is(other_next_request($id)->{type}{title}, 'superdoc', "the other worker's next request has the new type");
    is(here_next_request($id)->{type}{title}, 'superdoc', "and so does this one's");

    my $title = "Worker cache type change $$";
    is(($DB->getNode($title, 'superdoc') || {})->{node_id}, $id, 'it is found by title under the new type');
    ok(!$DB->getNode($title, 'document'), 'and not under the old one');
};

subtest "reordering an e2node's writeups" => sub {
    my $e2 = plant('Worker cache reorder', 'e2node');
    my @wu;
    for my $n (1 .. 3) {
        my $id = plant("Worker cache reorder ($n)", 'writeup',
            { parent_e2node => $e2, doctext => "writeup $n", publishtime => "2025-01-0$n 12:00:00" });
        $DB->insertIntoNodegroup($DB->getNodeById($e2, 'force'), -1, $id);
        push @wu, $id;
    }
    my $order = sub { [ @{ $_[0]->($e2)->{group} } ] };
    is_deeply($order->(\&other_next_request), \@wu, 'the other worker has them in order');
    is_deeply($order->(\&here_next_request),  \@wu, 'and so does this one');

    my $api = Everything::API::e2node->new;
    my $new = [ @wu[2, 0, 1] ];
    my $res = $api->reorder_writeups(request({ writeup_ids => $new }), $e2)->[1];
    ok($res->{success}, 'an editor reorders them') or diag explain $res;
    is_deeply($order->(\&other_next_request), $new, "the other worker's next request has the new order");
    is_deeply($order->(\&here_next_request),  $new, "and so does this one's");

    $new = [ @wu[1, 2, 0] ];
    $res = $api->reorder_writeups(request({ writeup_ids => $new, lock_order => 1 }), $e2)->[1];
    ok($res->{success}, 'reordered and locked');
    is_deeply($order->(\&other_next_request), $new, 'the other worker has that order');
    is_deeply($order->(\&here_next_request),  $new, 'and this one');
    is(here_next_request($e2)->{orderlock_user}, $root->{node_id}, 'and the lock');

    $res = $api->reorder_writeups(request({ reset_to_default => 1 }), $e2)->[1];
    ok($res->{success}, 'an editor resets the order');
    is_deeply($order->(\&other_next_request), \@wu, 'the other worker has them by publish time again');
    is_deeply($order->(\&here_next_request),  \@wu, 'and so does this one');
};

subtest "locking an account takes the member's drafts out of review" => sub {
    my %status = map { $_ => $DB->getNode($_, 'publication_status')->{node_id} } qw(review private findable);
    my ($asked, $mine) = map { plant("Worker cache lock $_", 'draft', { doctext => $_, publication_status => $status{$_} }) } qw(review private);
    is(other_next_request($asked)->{publication_status}, $status{review}, 'the other worker has one in review');

    my $res = Everything::API::admin->new->lock_user(request({}), $author->{node_id})->[1];
    ok($res->{success}, 'an admin locks the account') or diag explain $res;
    is(other_next_request($asked)->{publication_status}, $status{findable}, "the other worker's next request has it findable");
    is(other_next_request($asked)->{doctext}, 'review', 'with its text');
    is(other_next_request($mine)->{publication_status}, $status{private}, 'a private draft stays private');
    is($DB->sqlSelect('COUNT(*)', 'nodenote', "nodenote_nodeid=$asked"), 0, 'no note is added');
};

done_testing();
