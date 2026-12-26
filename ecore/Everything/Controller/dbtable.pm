package Everything::Controller::dbtable;

use Moose;
extends 'Everything::Controller';

# Controller for dbtable nodes
# Migrated from Everything::Delegation::htmlpage::dbtable_display_page, dbtable_index_page

sub display {
    my ($self, $REQUEST, $node) = @_;

    my $user = $REQUEST->user;
    my $DB = $self->DB;
    my $APP = $self->APP;

    # Only gods can view dbtable details
    unless ($APP->isAdmin($user->NODEDATA)) {
        return $self->refuse;
    }

    my $table_name = $node->title;

    # Get table status (engine, row count estimate)
    my $table_status = {};
    my $qh = $DB->{dbh}->prepare("SHOW TABLE STATUS LIKE ?");
    $qh->execute($table_name =~ s/([\\%_])/\\$1/gr);
    $table_status = $qh->fetchrow_hashref() || {};
    $qh->finish();

    my $engine = $table_status->{Engine} // 'Unknown';
    my $approx_rows = $table_status->{Rows} // 0;

    # The table is named by the node's title, which can be anything: only the name of a table that
    # exists goes into SQL.
    my $exists = $DB->is_sql_identifier($table_name) && $table_status->{Name};

    # Get field information
    my @fields = $exists ? $DB->getFieldsHash($table_name) : ();
    my @field_data;
    foreach my $field (@fields) {
        push @field_data, {
            name => $field->{Field},
            type => $field->{Type},
            null => $field->{Null},
            key => $field->{Key},
            default => $field->{Default},
            extra => $field->{Extra},
        };
    }

    # Get index information
    my @indexes;
    if ($exists) {
      my $idx_sth = $DB->{dbh}->prepare("SHOW INDEX FROM $table_name");
      $idx_sth->execute();
      while (my $rec = $idx_sth->fetchrow_hashref()) {
          push @indexes, {
              key_name => $rec->{Key_name},
              seq_in_index => $rec->{Seq_in_index},
              column_name => $rec->{Column_name},
              collation => $rec->{Collation},
              cardinality => $rec->{Cardinality},
              sub_part => $rec->{Sub_part},
              packed => $rec->{Packed},
              comment => $rec->{Comment} // $rec->{Index_comment} // '',
          };
      }
      $idx_sth->finish();
    }

    # Build user data
    my $user_data = {
        node_id  => $user->node_id,
        title    => $user->title,
        is_guest => $user->is_guest ? 1 : 0,
        is_admin => $user->is_admin ? 1 : 0,
    };

    # Build contentData for React
    my $content_data = {
        type => 'dbtable',
        table => {
            node_id => $node->node_id,
            name => $table_name,
            engine => $engine,
            approx_rows => int($approx_rows),
        },
        fields => \@field_data,
        indexes => \@indexes,
        user => $user_data,
    };

    return $self->render_react_page($REQUEST, $node, $content_data);
}

__PACKAGE__->meta->make_immutable();
1;
