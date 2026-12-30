package MockClass;

use strict;
use warnings;

=head1 NAME

MockClass - a class for a test to use in place of a real one, in a few lines

=head1 SYNOPSIS

    package MockThing {
        use MockClass;
        has 'title' => (default => 'a thing');
        has 'list'  => (default => sub { [] });
        has 'query' => (handles => ['param']);    # its param is the query's
    }
    my $thing = MockThing->new(title => 'another');
    $thing->title('a third');

Real objects are better wherever a test can use them.

=cut

my %DEFAULTS;

sub import {
    my $class = caller;
    strict->import;
    warnings->import;
    no strict 'refs';
    *{"${class}::has"} = sub {
        my ($name, %how) = @_;
        $DEFAULTS{$class}{$name} = $how{default};
        *{"${class}::$name"} = sub { my $self = shift; $self->{$name} = shift if @_; return $self->{$name} };
        foreach my $method (@{ $how{handles} || [] }) {
            *{"${class}::$method"} = sub { my $self = shift; return $self->$name->$method(@_) };
        }
    };
    *{"${class}::new"} = sub {
        my ($made, %given) = @_;
        my $defaults = $DEFAULTS{$class} || {};
        return bless { (map { $_ => ref $defaults->{$_} eq 'CODE' ? $defaults->{$_}->() : $defaults->{$_} } keys %$defaults), %given }, $made;
    };
    return;
}

1;
