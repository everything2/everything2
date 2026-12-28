use Object::Pad;

class Everything::Node::writeuptype :isa(Everything::Node);

# "definition" is for Webster 1913's entries and a "lede" heads its e2node, so only editors choose them,
# and the two accounts that bring in dictionary entries.
my %EDITORS_ONLY = map { $_ => 1 } qw(definition lede);
my %DICTIONARIES = map { $_ => 1 } ('Webster 1913', 'Virgil');

# May they give a writeup this type? One that has it already keeps it, whoever edits the writeup: some
# members' ledes are older than the rule. $current is the name of the type it has now, if it has one.
sub can_be_chosen_by
{
  my ($self, $user, $current) = @_;
  my $name = lc $self->title;
  return 1 if !$EDITORS_ONLY{$name} || $name eq lc($current // '');
  return $user->is_editor || $DICTIONARIES{$user->title} ? 1 : 0;
}

1;
