package Everything::Page::your_insured_writeups;

use Moose;
extends 'Everything::Page';
with 'Everything::Security::StaffOnly';

sub buildReactData
{
  my ($self, $REQUEST) = @_;

  # The writeups this editor insured that are still insured
  my $insured = $self->DB->getNode('insured', 'publication_status');
  return { writeups => [] } unless $insured;
  my $csr = $self->DB->sqlSelectMany('publish.publish_id', 'publish JOIN draft ON draft.draft_id = publish.publish_id',
    'publish.publisher=' . int($REQUEST->user->id) . ' AND draft.publication_status=' . int($insured->{node_id}));

  my $writeups = [];
  while(my $pubwu = $csr->fetchrow_hashref)
  {
    my $wu = $self->APP->node_by_id($pubwu->{publish_id});
    push @$writeups, $wu->json_reference if(defined($wu));
  }

  return { writeups => $writeups };
}

__PACKAGE__->meta->make_immutable;

1;
