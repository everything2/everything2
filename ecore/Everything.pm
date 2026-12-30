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
use Everything::NodeBase;
use Everything::HTMLRouter;
use Everything::Application;
use Everything::Configuration;
use Everything::Log;
use Everything::PluginFactory;
use Everything::Settings;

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
            initEverything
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

#############################################################################

sub printErr {
  print STDERR $_[0];
  return;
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
	# An object, as what runs in a Safe compartment (Everything::Serialization) can't find a class by its name
	my $log = bless {}, 'Everything::Log';
	$SIG{__WARN__} = sub { my $warning = shift; $log->warned($warning); };
	$SIG{__DIE__} = sub { my $error = shift; $log->died($error); };
	return;
}

#############################################################################
# end of package
#############################################################################

1;
