use Object::Pad;

class Everything::API::recent_node_notes :isa(Everything::API);

use namespace::autoclean;

=head1 NAME

Everything::API::recent_node_notes - recent node notes (editorial feedback), filterable + paginated

=head1 DESCRIPTION

Staff report: the most recent node notes, optionally only the viewer's own or with automated
lifecycle breadcrumbs hidden. Moved out of C<Everything::Page::recent_node_notes>'s buildReactData
(#4528): the Page is a pure gate, React reads the toggles/page off the URL and calls this.

  GET /api/recent_node_notes?onlymynotes=<0|1>&hidesystemnotes=<0|1>&page=<n>

Editor-only (the page carried C<Everything::Security::StaffOnly>). Ships data only; the copy for the
gate lives in React.

=cut

# What the site itself writes about drafts and writeups (add_note in Everything::Node::draft, writeup and
# node_forward). It's from whoever did it, so noter_user doesn't tell these from an editor's note. One pattern
# for Perl and for the database, so a page and its count agree.
my $AUTOMATIC = '^Published from draft$|^Republished writeup by |^Returned to drafts|^Removed(:| by)'
    . '|^(Un)?[Ii]nsured$|^Created by |requested review';

sub _is_automatic { my ($text) = @_; return defined $text && $text =~ /$AUTOMATIC/ ? 1 : 0 }

sub _editorial_sql { my ($DB) = @_; return 'notetext NOT REGEXP ' . $DB->quote($AUTOMATIC) }

sub routes { return { 'GET /' => 'list' }; }

sub list {
    my ($self, $REQUEST) = @_;
    my $DB   = $self->DB;
    my $USER = $REQUEST->user;

    return [$self->HTTP_OK, { success => 0, state => 'staff' }] unless $USER->is_editor;

    my $onlymynotes = ($REQUEST->param('onlymynotes')) ? 1 : 0;
    # "Hide automated notes" defaults ON; an explicit hidesystemnotes=0 turns it off.
    my $hs = $REQUEST->param('hidesystemnotes');
    my $hidesystemnotes = defined($hs) ? ($hs ? 1 : 0) : 1;
    my $page = $REQUEST->int_param('page', 0);
    $page = 0 if $page < 0;

    my $where = "1=1 ";
    if ($onlymynotes) {
        $where = "(noter_user=" . $USER->node_id . " OR notetext like " . $DB->quote("[" . $USER->title . "]%") . ")";
    } elsif ($hidesystemnotes) {
        $where = "noter_user != 0 AND " . _editorial_sql($DB);
    }

    my $from = "nodenote JOIN node ON node.node_id = nodenote.nodenote_nodeid";
    my $total = $DB->sqlSelect("count(*)", $from, $where);

    my $limit = 50;
    my $startat = $page * $limit;
    my $csr = $DB->sqlSelectMany("nodenote.*, node.title", $from,
        $where . " ORDER by nodenote.timestamp DESC, nodenote.nodenote_id DESC LIMIT $startat,$limit");

    my @notes;
    while (my $row = $csr->fetchrow_hashref) {
        my $noter_user = $row->{noter_user} // 0;
        my $noter;
        if ($noter_user > 1) {
            my $nu = $DB->getNodeById($noter_user);
            $noter = $nu->{title} if $nu;
        }
        my $is_auto = ($noter_user == 0) || _is_automatic($row->{notetext});

        push @notes, {
            node      => { node_id => int($row->{nodenote_nodeid}), title => $row->{title} },
            timestamp => $row->{timestamp},
            note      => $row->{notetext},
            noter     => $noter,
            kind      => $is_auto ? 'auto' : 'editorial',
        };
    }

    return [$self->HTTP_OK, {
        success         => 1,
        onlymynotes     => $onlymynotes,
        hidesystemnotes => $hidesystemnotes,
        total           => int($total),
        page            => $page,
        perpage         => $limit,
        notes           => \@notes,
    }];
}

1;

=head1 SEE ALSO

L<Everything::API>, L<Everything::PureGates>

=cut
