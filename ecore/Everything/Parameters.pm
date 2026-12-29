package Everything::Parameters;

use strict;
use warnings;

=head1 NAME

Everything::Parameters - the parameters a node can have

=head1 DESCRIPTION

A parameter is a named value set on one node, for what only a few nodes need: this usergroup's owner, that this page
can't be deleted. The values are in the C<nodeparam> table. A node object reads its own with C<parameter>, and
changes them with C<set_parameter> and C<remove_parameter>.

=cut

# Each parameter: what it's for, the types that can have it (any type if it doesn't say) and the values it takes (any
# if it doesn't say)
my %PARAMETERS = (
  # Users
  cancloak => { on => ['user'], takes => 'one',
    description => 'Grants the user a courtesy chatterbox cloaking utility' },
  level_override => { on => ['user'], takes => 'integer',
    description => 'Hard sets a level on a user' },
  hide_chatterbox_staff_symbol => { on => ['user'], takes => 'one',
    description => q{Hides the '@' or '$' symbol in the Other Users nodelet} },

  # Usergroups
  allow_message_archive => { on => ['usergroup'], takes => 'one',
    description => 'On usergroups, allow the messages to be archived' },
  usergroup_owner => { on => ['usergroup'], takes => 'integer',
    description => 'On usergroups, set the owner' },

  # E2nodes and writeups
  prevent_vote => { on => ['e2node', 'writeup'], takes => 'one',
    description => 'On e2nodes, writeups contained therein are no longer votable. On writeups, that writeup is unvotable' },
  allow_book_parameters => { on => ['writeup'], takes => 'one',
    description => 'Mark this writeup as being about a book, allowing other parameters' },
  book_isbn => { on => ['writeup'], takes => 'isbn',
    description => 'Mark this writeup as referring to a particular book isbn-10 or isbn-13' },
  book_edition => { on => ['writeup'],
    description => 'Mark this as being about a book of a particular edition' },
  book_numpages => { on => ['writeup'], takes => 'integer',
    description => 'Mark this as being about a book with a particular number of pages' },
  book_author => { on => ['writeup'],
    description => 'Mark this as being about a book with this author' },

  # Stylesheets and datastashes
  supported_sheet => { on => ['stylesheet'], takes => 'integer',
    description => 'Supported for general use' },
  depended_upon_sheet => { on => ['stylesheet'], takes => 'integer',
    description => 'Sheet is protected as it is required by a supported sheet' },
  last_update => { on => ['datastash'], takes => 'integer',
    description => 'When the stash was last updated' },

  # Any node. A type's own node turns something off for all of them (see allows in Everything::Node).
  prevent_nuke => { takes => 'one',
    description => 'Prevent the node from being nuked, via the Nuke node key' },
  disable_bookmark => { takes => 'integer',
    description => 'Prevent bookmarking on this node or type' },
  override_disable_bookmark => { takes => 'integer',
    description => 'Allow bookmarking on this node, even if it is disabled on the type' },
  disable_cool => { takes => 'integer',
    description => 'Prevent cool on this node or type' },
  override_disable_cool => { takes => 'integer',
    description => 'Allow cool on this node, even if it is disabled on the type' },
  disable_weblog => { takes => 'integer',
    description => 'Prevent weblogging on this node or type' },
  override_disable_weblog => { takes => 'integer',
    description => 'Allow weblog on this node, even if it is disabled on the type' },
  disable_category => { takes => 'integer',
    description => 'Prevent adding this node or nodetype to a category' },
  override_disable_category => { takes => 'integer',
    description => 'Allow category on this node, even if it is disabled on the type' },
);

my %TAKES = (
  one     => qr/\A1\z/,
  integer => qr/\A-?\d+\z/a,
  isbn    => qr/\A(?:\d{10}|\d{3}-\d{10})\z/a,
);

=head1 METHODS

=head2 for_type($type)

The parameters that nodes of this type (its title) can have: a reference to a hash of name to description.

=cut

sub for_type
{
  my ($class, $type) = @_;
  my %found;
  for my $name (keys %PARAMETERS)
  {
    my $on = $PARAMETERS{$name}{on};
    $found{$name} = $PARAMETERS{$name}{description} if !$on || grep { $_ eq $type } @$on;
  }
  return \%found;
}

=head2 takes($name, $value)

Whether the parameter can have this value.

=cut

sub takes
{
  my ($class, $name, $value) = @_;
  my $parameter = $PARAMETERS{$name // ''};
  return 0 unless $parameter && defined $value;
  my $takes = $parameter->{takes} or return 1;
  return $value =~ $TAKES{$takes} ? 1 : 0;
}

1;
