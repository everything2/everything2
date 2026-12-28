package Everything;

#############################################################################
#	Everything perl module.
#	Copyright 1999 Everything Development
#	http://www.everydevel.com
#
#	Format: tabs = 4 spaces
#
#############################################################################

use strict;
use warnings;
use DBI;
use DateTime;
use Everything::NodeBase;
use Everything::HTMLRouter;
use Everything::Application;
use Everything::Configuration;
use Everything::PluginFactory;

## no critic (ProhibitAutomaticExportation)

sub BEGIN
{
	use Exporter ();
	use vars	   qw($VERSION @ISA @EXPORT @EXPORT_OK %EXPORT_TAGS $CONF $FACTORY $ROUTER);
	@ISA=qw(Exporter);
	@EXPORT=qw(
            $APP
            $DB
            $FACTORY
            getId
            getNode
            getNodeById
            getType
            getVars
            setVars
            initEverything
            printLog
            );

	$CONF = Everything::Configuration->new;
	$ROUTER = Everything::HTMLRouter->new();

	foreach my $plugin ("API","Node","DataStash", "Controller", "Page")
	{
		$FACTORY->{lc($plugin)} = Everything::PluginFactory->new("Everything::$plugin");
		die $FACTORY->{lc($plugin)}->error_string if $FACTORY->{lc($plugin)}->error_string;
	}
}

use vars qw($DB);
use vars qw($APP);
# Used by Makefile.PL to determine the version of the install.
my $VERSION = 0.8;

#############################################################################
#
#   Shortcuts for the $DB and $APP methods used all over. New code calls those directly.
#
sub getNode		{ return $DB->getNode(@_); }
sub getNodeById		{ return $DB->getNodeById(@_); }
sub getType 		{ return $DB->getType(@_); }
sub isApproved		{ return $DB->isApproved(@_); }

#############################################################################

sub printErr {
  print STDERR $_[0];
  return;
}

sub printLog
{
  return $APP->printLog(@_);
}

sub getVars
{
  return $APP->getVars(@_);
}

#############################################################################
#	Sub
#		getId
#
#	Purpose
#		Opposite of getRef.  This makes sure we have node id's not hashes.
#
#	Parameters
#		Array of node hashes to convert to id's
#
#	Returns
#		An array (if there are more than one to be converted) of node id's.
#
sub getId
{
	return $DB->getId(@_);
}


#############################################################################
#	Sub
#		setVars
#
#	Purpose
#		This takes a hash of variables and assigns it to the 'vars' of the
#		given node.  If the new vars are different, we will update the
#		node.
#
#	Parameters
#		$NODE - a node id or hash of a node that joins on the
#		"settings" table which has a "vars" field to assign the vars to.
#		$varsref - the hashref to get the vars from
#
#	Returns
#		Nothing
#
sub setVars
{
	my ($NODE, $varsref) = @_;

	$DB->getRef($NODE);

	unless (exists $NODE->{vars}) {
		warn ("setVars:\t'vars' field does not exist for node ".getId($NODE)."
		perhaps it doesn't join on the settings table?\n");
	}

	# Compare and merge the vars as they'll be stored (undefined and false values become " ", as
	# getVarStringFromHash writes them), on a copy: the caller's hash keeps its own values (#4751).
	$varsref = { map { $_ => ($varsref->{$_} || ' ') } keys %{ $varsref || {} } };

	my $newVarsStr = $APP->getVarStringFromHash($varsref);
	my $currentVars = $$NODE{vars} // '';
	unless ($newVarsStr ne $currentVars)
        {
          return;
        }

	# Create a list of the vars-as-loaded
	my %originalVars = $APP->getVarHashFromStringFast($$NODE{vars});

	# Record just the modified vars
	my %modifiedVars = ();
	my @allVarNames = (keys %originalVars, keys %{$varsref});
	foreach my $newVar (@allVarNames) {
		$modifiedVars{$newVar} = $varsref->{$newVar}
			if defined($$varsref{$newVar}) and (!defined($originalVars{$newVar}) || $$varsref{$newVar} ne $originalVars{$newVar});
	}

	# Now lock the node's row in the DB, read its vars as they are now,
	#  poke in the modified vars, and then finally write it down
	# This way we avoid race conditions with vars being updated in multiple
	#  ways at once.  (No more infinite C!s.  q.q)
	my $updateSub = sub {
		my $currentVarString = $DB->sqlSelect('vars', 'setting', "setting_id = $$NODE{node_id}") || "";
		my %currentVars = $APP->getVarHashFromStringFast($currentVarString);
		map { $currentVars{$_} = $modifiedVars{$_}; } keys %modifiedVars;
		map { delete $currentVars{$_} if !defined $$varsref{$_}; } keys %currentVars;
		$NODE->{vars} = $APP->getVarStringFromHash(\%currentVars);
		my $superuser = -1;
		$DB->updateNode($NODE, $superuser, 1);
	};

	$DB->transactionWrap($updateSub);
	if(UNIVERSAL::can('Everything::HTML','processVarsSet'))
	{
		Everything::HTML::processVarsSet($NODE);
	}
	return;
}

#############################################################################
#	Sub
#		initEverything
#
#	Purpose
#		The "main" function.  Initialize the Everything module.
#
sub initEverything
{
	if($Everything::CONF->maintenance_message)
	{
		exit;
	}

	$DB ||= Everything::NodeBase->new;
	$DB->{cache}->clearSessionCache;
	$DB->closeTransaction();
	$APP ||= Everything::Application->new($DB, $CONF);

    ## no critic (RequireLocalizedPunctuationVars)
	$SIG{__WARN__} = sub { my $warning = shift; $APP->global_warn_handler($warning); };
	$SIG{__DIE__} = sub { my $error = shift; $APP->global_die_handler("DIE handler: $error"); };
	return;
}

#############################################################################
# end of package
#############################################################################

1;
