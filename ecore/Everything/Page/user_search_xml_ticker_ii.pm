package Everything::Page::user_search_xml_ticker_ii;

use Moose;
extends 'Everything::Page';
with 'Everything::XMLTicker';

has 'mimetype' => (default => 'application/xml', is => 'ro');

=head1 NAME

Everything::Page::user_search_xml_ticker_ii - User Search XML Ticker II

=head1 DESCRIPTION

Returns XML listing a user's writeups with detailed metadata including
reputation, votes, cools, writeup type, and parent e2node.

Supports query parameters:
- searchuser: Username to search (defaults to current user)
- startat: Offset for pagination (default 0)
- count: Number of results (default 50)
- sort: Sort order (rep, title, creation, publication)
- nolimit: Remove LIMIT clause (members; a guest gets at most 500 at a time)
- nosort: Remove ORDER BY clause

=head1 METHODS

=head2 generate_xml($REQUEST, $node)

Generates XML listing user's writeups with metadata.

=cut

sub generate_xml {
    my ($self, $REQUEST, $node) = @_;
    my $query = $REQUEST->cgi;
    my $USER = $REQUEST->user->NODEDATA;
    my $XG = $self->xml_generator;

    my $searchuser = $query->param("searchuser");
    $searchuser = $self->DB->getNode($searchuser, "user") if defined($searchuser);
    $searchuser ||= $USER;

    my $startat = $query->param("startat") || "0";
    $startat =~ s/[^\d]//g;

    my $limit = $query->param("count") || "50";
    $limit =~ s/[^\d]//g;
    # Digits only by here; a member may ask for a whole list, a guest gets a page of it
    $startat = "0"  if $startat !~ /\A\d{1,9}\z/;
    $limit   = "50" if $limit !~ /\A\d{1,9}\z/;
    my $guest = $REQUEST->user->is_guest;
    $limit = 500 if $guest && ($limit > 500 || $query->param("nolimit"));
    $limit = " LIMIT $startat,$limit ";
    $limit = "" if $query->param("nolimit") && !$guest;

    my $o = " ORDER BY ";
    my $sortchoices = {
        'rep' => "$o reputation DESC",
        'rep_asc' => "$o reputation",
        'title' => "$o title",
        'creation' => "$o publishtime DESC",
        'creation_asc' => "$o publishtime",
        'publication' => "$o publishtime DESC",
        'publication_asc' => "$o publishtime"
    };
    my $sort_param = $query->param("sort") // '';
    my $sort = $sortchoices->{$sort_param} // $sortchoices->{creation};
    $sort = "" if $query->param("nosort");

    my $wuCount = $self->DB->sqlSelect('count(*)','node',
        "author_user=$searchuser->{node_id} AND type_nodetype=117");

    my $own = $searchuser->{node_id} == $USER->{node_id};

    # The page of writeups first, then what's shown about each, all in one query. The votes are only
    # counted for the writer's own list, the only one that shows them.
    my $votes = $own ? q|,
            (SELECT COUNT(*) FROM vote WHERE vote_id = w.node_id AND weight = 1) AS up,
            (SELECT COUNT(*) FROM vote WHERE vote_id = w.node_id AND weight = -1) AS down| : '';
    my $rows = $self->DB->{dbh}->selectall_arrayref(qq|
        SELECT w.*, parent.title AS parent_title, wrtype.title AS wrtype,
            (SELECT COUNT(*) FROM coolwriteups WHERE coolwriteups_id = w.node_id) AS cools$votes
        FROM (SELECT node_id, title, reputation, publishtime, notnew, parent_e2node, wrtype_writeuptype,
                ROW_NUMBER() OVER ($sort) AS place
                FROM node JOIN writeup ON node_id=writeup_id
               WHERE author_user=$searchuser->{node_id} $sort $limit) w
        LEFT JOIN node parent ON parent.node_id = w.parent_e2node
        LEFT JOIN node wrtype ON wrtype.node_id = w.wrtype_writeuptype
        ORDER BY w.place|, { Slice => {} }) || [];

    my @writeups;

    foreach my $n (@$rows)
    {
        my %attrs = (createtime => $n->{publishtime}, cools => $n->{cools}, wrtype => $n->{wrtype});
        $attrs{hidden} = $n->{notnew} || 0 if $own;

        my @wu_content;
        push @wu_content, $XG->rep({up => $n->{up}, down => $n->{down}}, $n->{reputation}) if $own;
        push @wu_content, $XG->e2link({node_id => $n->{node_id}}, $n->{title});
        push @wu_content, $XG->parent(
            $XG->e2link({node_id => $n->{parent_e2node}}, $n->{parent_title})
        );

        push @writeups, $XG->wu(\%attrs, @wu_content);
    }

    return $self->xml_header() . $XG->usersearch(
        {user => $searchuser->{title}, writeupCount => $wuCount},
        @writeups
    );
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>, L<Everything::XMLTicker>

=cut
