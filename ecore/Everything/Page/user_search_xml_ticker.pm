package Everything::Page::user_search_xml_ticker;

use Moose;
extends 'Everything::Page';

use Everything::XML;

has 'mimetype' => (default => 'application/xml', is => 'ro');

=head1 NAME

Everything::Page::user_search_xml_ticker - User Search XML Ticker

=head1 DESCRIPTION

Returns writeups by a specific user in XML format. Shows reputation and vote
details for the authenticated user viewing their own writeups.

Query parameters:
- usersearch: Username to search for (defaults to authenticated user)

=head1 METHODS

=head2 display($REQUEST, $node)

Returns XML feed of user's writeups.

=cut

sub display {
    my ($self, $REQUEST, $node) = @_;
    my $query = $REQUEST->cgi;
    my $USER = $REQUEST->user->NODEDATA;

    my $uid = Everything::getId($USER);
    my $otherid = $query->param('usersearch');
    $otherid = $otherid ? Everything::getNode($otherid, 'user') : 0;
    $otherid = $otherid->{node_id} if $otherid;
    $otherid ||= $uid;
    my $fingerSelf = $otherid == $uid;

    my $XG = Everything::XML::generator();

    # One query for the whole list. A guest gets the latest 500; members get everything.
    my $limit = $REQUEST->user->is_guest ? 'LIMIT 500' : '';
    my $csr = $self->DB->{dbh}->prepare(qq|
        SELECT w.*, cooler.title AS cooler_title,
            (SELECT COUNT(*) FROM vote WHERE vote_id = w.node_id) AS votescast
        FROM (SELECT node_id, title, reputation, parent_e2node, cooled, publishtime,
                (SELECT cooledby_user FROM coolwriteups WHERE coolwriteups_id = node_id LIMIT 1) AS cooledby
                FROM node JOIN writeup ON node_id=writeup_id
               WHERE author_user=$otherid ORDER BY publishtime DESC $limit) w
        LEFT JOIN node cooler ON cooler.node_id = w.cooledby
        ORDER BY w.publishtime DESC|);
    $csr->execute;
    my @parts;
    my $U = $self->DB->getNodeById($otherid);

    push @parts, $XG->INFO({
        site => $self->CONF->site_url,
        sitename => $self->CONF->site_name,
        servertime => scalar(localtime(time)),
        experience => $U->{experience}
    }, 'Rendered by the User Search XML Ticker'), "\n";

    while (my $N = $csr->fetchrow_hashref) {
        my $cooledby_user = $N->{cooled} ? ($N->{cooler_title} || '(a former user)') : '';
        my $votescast = $N->{votescast};
        my $p = ($votescast + $N->{reputation}) / 2;
        my $m = ($votescast - $N->{reputation}) / 2;

        my $curwu = {
            node_id => Everything::getId($N),
            parent_e2node => $N->{parent_e2node},
            cooled => $N->{cooled},
            cooledby_user => $cooledby_user,
            createtime => $N->{publishtime}
        };
        if ($fingerSelf) {
            $curwu->{'reputation'} = $N->{reputation};
            $curwu->{upvotes} = $p;
            $curwu->{downvotes} = $m;
        }
        $N->{title} =~ s/\[/\&#91\;/g;
        $N->{title} =~ s/\]/\&#93\;/g;

        push @parts, $XG->writeup($curwu, $N->{title}), "\n";
    }

    return [$self->HTTP_OK, qq{<?xml version="1.0"?>\n} . $XG->USERSEARCH(@parts), {type => $self->mimetype}];
}

__PACKAGE__->meta->make_immutable;
1;

=head1 SEE ALSO

L<Everything::Page>

=cut
