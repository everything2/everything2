package Everything::API::documents;

use Moose;
extends 'Everything::API';

sub routes {
    return {
        '/:id' => 'update(:id)',
    };
}

# The types whose pages edit their text here. Other types built on document (drafts, writeups,
# stylesheets, superdocs...) have rules and endpoints of their own.
my %EDITABLE_TYPE = map { $_ => 1 } qw(document edevdoc oppressor_document);

sub update {
    my ($self, $REQUEST, $id) = @_;

    # Must be logged in
    if ($REQUEST->is_guest) {
        return [$self->HTTP_UNAUTHORIZED, {success => 0, error => 'Must be logged in'}];
    }

    my $doc = $self->APP->node_by_id($id);
    unless ($doc && $EDITABLE_TYPE{$doc->type->title}) {
        return [$self->HTTP_OK, {success => 0, error => 'Document not found'}];
    }

    my $user = $REQUEST->user;
    unless ($doc->can_edit($user)) {
        return [$self->HTTP_OK, {success => 0, error => 'Permission denied'}];
    }
    my $node = $doc->NODEDATA;

    # Get POST data
    my $data = $REQUEST->JSON_POSTDATA;

    unless ($data && defined $data->{doctext}) {
        return [$self->HTTP_OK, {success => 0, error => 'Missing doctext'}];
    }

    # Update the document
    $node->{doctext} = $data->{doctext};

    # Update the node in database
    $self->DB->updateNode($node, $user->node_id);

    return [$self->HTTP_OK, {
        success => 1,
        document => {
            node_id => $node->{node_id},
            title => $node->{title},
            doctext => $node->{doctext},
        }
    }];
}

__PACKAGE__->meta->make_immutable;

1;
