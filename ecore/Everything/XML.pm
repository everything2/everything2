package Everything::XML;

use strict;
use warnings;
use XML::Generator;

=head1 NAME

Everything::XML - the XML::Generator every E2 XML output uses

=head1 SYNOPSIS

    my $XG = Everything::XML::generator();          # or generator(':pretty')
    my @items;
    push @items, $XG->e2link({node_id => $id}, $title), "\n";
    print $XG->results("\n", @items);

=head1 DESCRIPTION

C<generator()> returns an XML::Generator that treats every plain string it is given as text:
C<&>, C<< < >> and C<< > >> in content, and C<"> in attribute values, are always escaped, including
an C<&> that looks like the start of an entity. Pass raw values (titles, message text, doctext);
don't escape them first, or they are escaped twice.

Generator output passed back in as content is kept as markup. Strings glued together with C<.>
are plain strings, so they are escaped as text: to nest elements, pass the pieces as a list
(C<< $XG->outer("\n", @inner) >>), not as one concatenated string.

=cut

sub generator {
    my (@options) = @_;
    return XML::Generator->new(@options, escape => 'always,even-entities');
}

1;
