#!/usr/bin/perl -w
## no critic (ValuesAndExpressions ProhibitMagicNumbers ProhibitInterpolationOfLiterals)
#############################################################################
# 470_seclog_subjects.t
#
# Security Monitor's Subject column (#4279): what staff do to an account or a writeup
# is logged with that account or writeup as its subject, through the real app; and
# tools/jobs/seclog_subjects.pl fills in the old entries that only name it in their text.
#############################################################################
use strict;
use warnings;

use FindBin;
use lib "$FindBin::Bin/../ecore", "$FindBin::Bin/lib", "/var/libraries/lib/perl5";

use Test::More;
use Everything;
use Everything::SecurityLog qw(:events);
use WriteTest;

my $t = WriteTest->new('subj') or plan skip_all => 'app.psgi unavailable';
my ($DB, $APP) = ($t->DB, $t->APP);
my $JOB  = "$FindBin::Bin/../tools/jobs/seclog_subjects.pl";
my $last = sub { return int($t->field('MAX(seclog_id)', 'seclog', '1=1') || 0) };

# The request succeeds, and its entry is about this node
sub about {
    my ($name, $subject, $event, $as, $path, $body) = @_;
    my $before = $last->();
    my $r = $t->post($as, $path, $body || {});
    ok($r->{success} // 1, "$name: done") or diag explain $r;
    my $logged = $DB->sqlSelectHashref('*', 'seclog', "seclog_id > $before AND seclog_event = $event AND seclog_user = $as",
        'ORDER BY seclog_id DESC LIMIT 1') || {};
    return is($logged->{seclog_subject}, $subject, "$name: the subject is who or what it was done to")
        || diag('logged: ', $logged->{seclog_details} // 'nothing');
}

subtest 'what staff do to an account' => sub {
    my $member = $t->member(GP => 100, experience => 100);
    my $name   = $t->title($member);
    my $root   = $t->root;
    my $gift   = sub { return { users => [ { username => $name, amount => 2 } ] } };

    about('GP',            $member, SECLOG_SUPERBLESS,     $t->editor, '/api/superbless/grant_gp', $gift->());
    about('XP',            $member, SECLOG_XP_SUPERBLESS,  $root, '/api/superbless/grant_xp', $gift->());
    about('C!s',           $member, SECLOG_COOLS_BESTOWED, $root, '/api/superbless/grant_cools', $gift->());
    about('Websterbless',  $member, SECLOG_WEBSTERBLESS,   $t->editor, '/api/websterbless/bless', { blessings => [ { user => $name } ] });
    about('teddy bear',    $member, SECLOG_SUPERBLESS,     $root, '/api/teddybear/hug', { users => [ { username => $name } ] });
    about('fiery bear',    $member, SECLOG_SUPERBLESS,     $root, '/api/superbless/fiery_hug', { users => [ { username => $name } ] });
    my $kind = $t->field('node_id', 'node', "title='writeup' AND type_nodetype=" . $DB->getType('sustype')->{node_id});
    about('suspension',    $member, SECLOG_SUSPENSION,     $root, "/api/suspension/$_", { username => $name, sustype_id => $kind }) for qw(suspend unsuspend);
    about('lock',          $member, SECLOG_ACCOUNT_LOCK,   $root, "/api/admin/user/$member/lock");
    about('unlock',        $member, SECLOG_ACCOUNT_UNLOCK, $root, "/api/admin/user/$member/unlock");
    about('raw field',     $member, SECLOG_NODE_EDIT,      $root, "/api/admin/node/$member/basicedit", { fields => { doctext => 'Hello.' } });
};

subtest 'what staff do to a writeup' => sub {
    my $author  = $t->member(numwriteups => 1);
    my $e2node  = $t->node('a place to write', 'e2node');
    my $writeup = $t->writeup($e2node, $author);

    about($_, $writeup, SECLOG_WRITEUP_INSURANCE, $t->editor, "/api/admin/writeup/$writeup/insure") for qw(insured uninsured);
    about('removed', $writeup, SECLOG_NODE_REMOVE, $t->editor, "/api/admin/writeup/$writeup/remove", { reason => 'to see' });
    my $thing = $DB->getNode('thing', 'writeuptype')->{node_id};
    about('republished', $writeup, SECLOG_NODE_REMOVE, $t->editor, "/api/drafts/$writeup/republish",
        { e2node_id => $e2node, e2node_title => $t->title($e2node), wrtype_writeuptype => $thing });

    $APP->unpublish_writeup($DB->getNodeById($t->root), $t->fresh($writeup), 'parent node deleted');
    is($t->field('seclog_subject', 'seclog', "seclog_event=@{[SECLOG_MASSACRE]} AND seclog_details LIKE '[" . $t->stamp . "%'"),
        $writeup, 'taken down with its e2node: the kill reason is about the writeup');

    my $lost = $t->node('lost and found', 'document');
    $DB->nukeNode($t->fresh($lost), $DB->getNodeById($t->root));
    about('resurrected', $lost, SECLOG_RESURRECTION, $t->root, '/api/resurrect/node', { node_id => $lost });
};

# An old entry: written long ago, by root, with no subject. Returns its seclog_id.
sub old_entry {
    my ($event, $details, %o) = @_;
    $DB->sqlInsert('seclog', { seclog_event => $event, seclog_user => $t->root, seclog_details => $details,
        seclog_time => $o{at} // '2015-05-05 05:05:05', (exists $o{subject} ? (seclog_subject => $o{subject}) : ()) });
    return $last->();
}

subtest 'the old entries' => sub {
    my $after   = $last->();
    my $long_ago = sub { my ($id, $when) = @_; $DB->sqlUpdate('node', { createtime => $when // '2010-01-01 00:00:00' }, "node_id=$id"); return $id };
    my $member  = $long_ago->($t->member);
    my $name    = $t->title($member);
    my $newcomer = $t->member;
    my $e2node  = $long_ago->($t->node('an old place', 'e2node'));
    my $place   = $t->title($e2node);
    my $writeup = $long_ago->($t->writeup($e2node, $member));
    my $draft   = $long_ago->($t->node('taken down', 'draft', $member));
    my $bare    = $t->title($draft);
    my $other   = $long_ago->($t->node('taken down', 'draft', $t->root));    # someone else's, same title
    my $twin    = $long_ago->($t->node('two of a kind', 'document'));
    my $twin2   = $long_ago->($t->node('two of a kind', 'e2node'));
    my $alone   = $long_ago->($t->node('one of a kind', 'document'));
    my $noted   = sub { my ($id, $at) = @_; $DB->sqlInsert('nodenote', { nodenote_nodeid => $id, noter_user => $t->root, notetext => 'Removed by [root[user]]', timestamp => $at }) };
    $noted->($draft, '2015-05-05 05:05:06');
    $noted->($other, '2016-06-06 06:06:06');

    my %expect;    # seclog_id => [what it is, subject]
    my $case = sub { my ($what, $subject, @entry) = @_; $expect{ old_entry(@entry) } = [ $what, $subject ]; return };
    my $shop = 'at the [E2 Gift Shop].';

    $case->('signed up',        $member,  SECLOG_USER_SIGNUP, qq{Created user <a href="/user/x">$name</a> (reCAPTCHA score=1); IP: 192.0.2.1}, at => '2010-01-01 00:00:01');
    $case->('signed up, older', $member,  SECLOG_USER_SIGNUP, "Created new user: username $name, IP: 192.0.2.1", at => '2010-01-01 00:00:01');
    $case->('locked',           $member,  SECLOG_ACCOUNT_LOCK, "$name\'s account was locked by root");
    $case->('blessed',          $member,  SECLOG_BLESS, "$name was blessed 10xp by root");
    $case->('superblessed',     $member,  SECLOG_SUPERBLESS, "$name was superblessed -10 GP by root");
    $case->('hugged',           $member,  SECLOG_SUPERBLESS, "root hugged $name using the [Giant Teddy Bear suit] for 2 GP.");
    $case->('websterblessed',   $member,  SECLOG_WEBSTERBLESS, "root [Websterbless|Websterblessed] $name with 3 GP.");
    $case->('given votes',      $member,  SECLOG_BESTOW_VOTES, "$name was given 25 votes by root");
    $case->('sold votes',       $member,  SECLOG_VOTES_GIVEN, "root gave 5 of their votes to $name $shop");
    $case->('given a C!',       $member,  SECLOG_CHING_GIVEN, "root gave a C! to $name $shop");
    $case->('given a star',     $member,  SECLOG_STARS_AWARDED, "[root] gave a Shiny Gold Star to [$name] $shop");
    $case->('given an egg',     $member,  SECLOG_EGGS_GIVEN, "root gave an easter egg to $name $shop");
    $case->('sanctified',       $member,  SECLOG_SANCTIFY, "root sanctified $name with 10 GP.");
    $case->('recalculated',     $member,  SECLOG_XP_RECALC, "root recalculated $name\'s XP");
    $case->('suspended',        $member,  SECLOG_SUSPENSION, "$name was suspended from writeup by root");
    $case->('password asked',   $member,  SECLOG_PASSWORD_RESET, qq{$name ($member) requested a passwd u:"$name" and e:""});
    $case->('link asked',       $member,  SECLOG_PASSWORD_RESET, "reset link requested for [$name\[user]] (someone\@example.com)");
    $case->('raised',           $alone,   SECLOG_RESURRECTION, $t->title($alone) . " (id: $alone) was raised from its tomb");
    $case->('a note',           $alone,   SECLOG_NODENOTE, 'removed note on [' . $t->title($alone) . ']');
    $case->('a parameter',      $alone,   SECLOG_PARAMETER_CHANGE, "Set parameter 'prevent_nuke' as '1' on '" . $t->title($alone) . "'");
    $case->('insured',          $writeup, SECLOG_WRITEUP_INSURANCE, qq{root insured "$place (thing)" by $name});
    $case->('moved',            $e2node,  SECLOG_WRITEUP_REPARENT, "Somewhere (thing) by [$name] was moved to [$place (thing)]");
    $case->('moved, later',     $e2node,  SECLOG_WRITEUP_REPARENT, "Reparented writeup: 'Somewhere (idea)' by $name -> '$place (thing)' (from e2node 5)");
    $case->('returned',         $draft,   SECLOG_NODE_REMOVE, qq{$name returned "$bare (thing)" to drafts});
    $case->('removed',          $draft,   SECLOG_NODE_REMOVE, qq{root removed "$bare (thing)" by $name: spam});
    $case->('kill reason',      $draft,   SECLOG_MASSACRE, "[$bare] by [$name] was removed: spam");

    $case->('a name nobody has',             undef, SECLOG_ACCOUNT_LOCK, "$name nobody's account was locked by root");
    $case->('a name in other capitals',      undef, SECLOG_ACCOUNT_LOCK, uc($name) . "'s account was locked by root");
    $case->('a name someone took later',     undef, SECLOG_ACCOUNT_LOCK, $t->title($newcomer) . "'s account was locked by root");
    $case->('a signup under an older name',  undef, SECLOG_USER_SIGNUP, "Created new user: username $name, IP: 192.0.2.1");
    $case->('a refused signup',              undef, SECLOG_USER_SIGNUP, "Rejected username $name: matches someone");
    $case->('two things with that title',    undef, SECLOG_NODENOTE, 'removed note on [' . $t->title($twin) . ']');
    $case->('an id with another name now',   undef, SECLOG_RESURRECTION, "Something else (id: $alone) was raised from its tomb");
    $case->('an id that is no account',      undef, SECLOG_PASSWORD_RESET, qq{nodetype (1) requested a passwd u:"" and e:""});
    $case->('a removal with no note',        undef, SECLOG_MASSACRE, "[$bare] by [$name] was removed", at => '2014-04-04 04:04:04');
    $case->("a note on someone else's",      undef, SECLOG_MASSACRE, "[$bare] by [$name] was removed", at => '2016-06-06 06:06:06');
    $case->('words with no name',            undef, SECLOG_MASSACRE, "$bare was killed: ");
    $case->('one that has a subject',   $t->editor, SECLOG_ACCOUNT_LOCK, "$name\'s account was locked by root", subject => $t->editor);

    my @ids     = sort { $a <=> $b } keys %expect;
    $t->at_end(sub { $DB->sqlDelete('seclog', 'seclog_id IN (' . join(',', @ids) . ')') });
    my $to_fill = grep { defined $_->[1] && $_->[1] != $t->editor } values %expect;
    my $rows    = sub { return $DB->{dbh}->selectall_hashref('SELECT * FROM seclog WHERE seclog_id IN (' . join(',', @ids) . ')', 'seclog_id') };
    my $run     = sub { my ($env) = @_; my $out = `E2_SECLOG_AFTER=$after $env perl $JOB 2>&1`; return ($? >> 8, $out) };
    my $before  = $rows->();

    # Other tests log things meanwhile, so the totals are only a floor.
    my ($rc, $out) = $run->('');
    is($rc, 0, 'the dry run finishes') or diag $out;
    my ($counted) = $out =~ /\] (\d+) of \d+ to fill in \(dry run/;
    cmp_ok($counted // 0, '>=', $to_fill, 'it counts what it would fill in');
    is_deeply($rows->(), $before, '... and changes nothing');
    unlike($out, qr/\Q$name\E|\Q$bare\E|192\.0\.2/, '... and prints nothing an entry says');

    ($rc, $out) = $run->('E2_APPLY=1 E2_SECLOG_EVENTS=' . SECLOG_BLESS);
    is($rc, 0, 'it runs for one event') or diag $out;
    is(scalar(grep { !defined $before->{$_}{seclog_subject} && defined $rows->()->{$_}{seclog_subject} } @ids), 1, '... and leaves the others');

    ($rc, $out) = $run->('E2_APPLY=1');
    is($rc, 0, 'it fills them in') or diag $out;
    my $now = $rows->();
    is($now->{$_}{seclog_subject}, $expect{$_}[1], ($expect{$_}[1] ? '' : 'left alone: ') . $expect{$_}[0]) for @ids;
    delete $_->{seclog_subject} for values %$now, values %$before;
    is_deeply($now, $before, 'nothing else about an entry changes, its time included');

    my $filled = $rows->();
    ($rc, $out) = $run->('E2_APPLY=1');
    is($rc, 0, 'a second run finishes') or diag $out;
    is_deeply($rows->(), $filled, '... and changes nothing more');

    ($rc, $out) = $run->('E2_SECLOG_EVENTS=7');
    isnt($rc, 0, 'an event whose entries are about nobody is refused');
    $t->nobody_visited;
};

done_testing();
