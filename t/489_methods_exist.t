#!/usr/bin/perl
# Every method one of our classes calls on itself is one it has. Perl only finds out when the
# line runs, which for the rare branches is in front of a visitor.
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../ecore", '/var/libraries/lib/perl5';
use Test::More;
use B ();
use Module::Runtime qw(use_module);
use Everything;

my $lib = "$FindBin::Bin/../ecore";
my @files = split /\n/, qx{grep -rlE '^(class |package Everything::Configuration;)' $lib/Everything};
cmp_ok(scalar @files, '>', 300, 'found the classes');

my @missing;
foreach my $file (@files) {
    my $class = $file =~ s{^\Q$lib\E/|\.pm$}{}gr =~ s{/}{::}gr;
    use_module($class);
    open(my $fh, '<', $file) or die "$file: $!";
    my %called;
    while (my $line = <$fh>) {
        next if $line =~ /^\s*#/;
        $called{$1} //= $. while $line =~ /\$(?:self|this)->(\w+)\b(?!::)/g;
    }
    push @missing, map { "$class line $called{$_}: $_" } grep { !$class->can($_) } sort keys %called;
}
is_deeply(\@missing, [], 'they have every method they call on themselves');

is(qx{grep -rlE '^ *(use|require) +(Moose|Paws|DateTime)\\b' $lib $FindBin::Bin $FindBin::Bin/../cron $FindBin::Bin/../jobs}, '', 'and nothing uses Moose, Paws or DateTime, which are no longer installed');

# The same for functions, from what Perl compiled: a call to one that was never imported compiles too.
my (%walked, @undefined);
foreach my $file (@files) {
    my $class = $file =~ s{^\Q$lib\E/|\.pm$}{}gr =~ s{/}{::}gr;
    use_module($class);
    no strict 'refs';    ## no critic (ProhibitNoStrict)
    foreach my $name (sort keys %{"${class}::"}) {
        next unless defined &{"${class}::$name"};
        my $code = \&{"${class}::$name"};
        my $gv = B::svref_2object($code)->GV;
        walk($code, "${class}::$name") if !$gv->can('STASH') || $gv->STASH->NAME eq $class;
    }
}
cmp_ok(scalar keys %walked, '>', 1000, 'looked through what they compile to');
is_deeply(\@undefined, [], '  and every function they call exists');

sub walk {
    my ($code, $who) = @_;
    my $cv = B::svref_2object($code);
    return if $walked{$$cv}++ || !${ $cv->ROOT };
    my @pad = ($cv->PADLIST->ARRAY)[1]->ARRAY;
    my @ops = ($cv->ROOT);
    while (my $op = shift @ops) {
        if ($op->name eq 'gv' && ${ $op->next } && $op->next->name eq 'entersub') {
            my $gv = $op->can('padix') ? $pad[ $op->padix ] : $op->gv;
            push @undefined, "$who calls " . $gv->STASH->NAME . '::' . $gv->NAME if $gv->isa('B::GV') && !defined &{ $gv->object_2svref };
        }
        next unless $op->flags & B::OPf_KIDS;
        for (my $kid = $op->first; $$kid; $kid = $kid->sibling) { push @ops, $kid }
    }
    # The anonymous subs in it
    walk($_->object_2svref, $who) foreach grep { $_->isa('B::CV') } @pad;
    return;
}

done_testing();
