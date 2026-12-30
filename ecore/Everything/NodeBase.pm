package Everything::NodeBase;

#############################################################################
#	Everything::NodeBase
#		Wrapper for the Everything database and cache.  
#
#	Copyright 1999 Everything Development Inc.
#	Format: tabs = 4 spaces
#
#############################################################################

use strict;
use warnings;
use DBI;
use Everything;
use Everything::Application;
use Everything::Log;
use Everything::Constants;
use Everything::NodeCache;
use Everything::Password ();
use Everything::Search;
use Everything::Delegation::maintenance;
use Test::Deep::NoTest;
use JSON;
use Try::Tiny;
use Scalar::Util ();   # called fully-qualified: Test::Deep::NoTest already exports a `blessed`

## no critic (ProhibitAutomaticExportation)

# Columns updateNode never writes. Each has one dedicated writer that sets it with its own
# targeted UPDATE, so a node copy loaded earlier (often the long-lived cached one) holds a stale
# value; writing that back would roll the column back. user.lasttime, the "last seen" time, is
# set only by Everything::Request when a signed-in user makes a request, and old accounts keep it
# as a memorial, so ordinary saves (profile, VARS, GP, admin edits) must never touch it.
# insertNode still sets these on a brand-new node.
our %UPDATE_NEVER_WRITES = ( user => { lasttime => 1 } );

# A member's spendable numbers. Whatever spends or grants them writes them itself, one at a time
# and from a fresh row (one_at_a_time, and add_gp and the like in Everything::Node::user). Every other save of a member works from
# a copy read earlier, so it leaves these alone: see Everything::Settings->save and update_node_except_balances.
our %BALANCES = ( user => { map { $_ => 1 } qw(GP experience votesleft) } );
our $leave_balances = 0;

# Columns a tomb copy never keeps, by table: an account's credentials. A resurrected account
# comes back with no usable password and sets a new one through a password reset (its email
# address stays in the copy for that).
our %TOMB_NEVER_STORES = ( user => [qw(passwd salt user_salt validationkey session_id)] );

# Keys no tomb copy keeps, whatever its type: _ORIGINAL_VALUES is an in-memory snapshot of the
# node as loaded (old code stored it, credentials and all); nothing reads it back.
our @TOMB_NEVER_STORES_ANY = qw(_ORIGINAL_VALUES);

# Nodetypes that still exist but nothing routes any more: a stored copy of one isn't resurrected.
# (Most htmlcode copies are blank and would be harmless; the type just isn't used.)
our %RETIRED_NODETYPES = ( htmlcode => 1 );

sub BEGIN
{
	use Exporter ();
	use vars qw($VERSION @ISA @EXPORT @EXPORT_OK %EXPORT_TAGS);
	@ISA=qw(Exporter);
	@EXPORT=qw(
		getCache
		getDatabaseHandle
		getAllTypes
		getNodetypeTables

		sqlDelete
		sqlInsert
		sqlUpdate
		sqlSelect
		sqlSelectMany
		sqlSelectHashref

		getFields
		getFieldsHash

		tableExists
		createNodeTable
		dropNodeTable
		addFieldToTable
		dropFieldFromTable

		getNodeParam
		getNodeParams
		setNodeParam
		deleteNodeParam
		getNodesWithParam

		quote
		genWhereString

		closeTransaction
		);
}

use vars qw($EDS);

#############################################################################
#	Sub
#		new
#
#	Purpose
#		Constructor for is module
#
#	Parameters
#		$dbname - the database name to connect to
#		$staticNodetypes - a performance enhancement.  If the nodetypes in
#			your system are fairly constant (you are not changing their
#			permissions dynmically or not manually changing them often) set
#			this to 1.  By turning this on we will derive the nodetypes
#			once and thus save that work each time we get a nodetype.  The
#			downside to this is that if you change a nodetype, you will need
#			to restart your web server for the change to take. 
#
#	Returns
#		A new NodeBase object
#
sub new
{
	my ($className) = @_;
	my $this = {};

	bless $this, $className;

    my $dbname = $Everything::CONF->database;
	# A connection to this database does not exist.  Create one.
	my ($user,$pass, $dbserv, $dbport) = ($Everything::CONF->everyuser, $Everything::CONF->everypass, $Everything::CONF->everything_dbserv, $Everything::CONF->everything_dbport);
	my $dbh_props = {
		AutoCommit => 1,
		mysql_enable_utf8mb4 => 1,
		mysql_auto_reconnect => 1,  # Auto-reconnect on connection loss
		PrintError => 1,            # Log errors
		RaiseError => $Everything::CONF->stop_on_query_error,
	};

	# connect_cached (DBI-native per-process handle caching) replaces Apache::DBI,
	# which is mod_perl-only -- this decouples the connection layer ahead of the
	# PSGI/Starman migration (#4228). AutoCommit=1 (above) means no open transactions
	# need Apache::DBI's cleanup-rollback, and mysql_auto_reconnect=1 covers stale-
	# handle recovery between requests. $dbh_props holds only scalars, so the
	# connect_cached key is stable across calls (no spurious cache misses).
	my $dbh = DBI->connect_cached("DBI:mysql:database=$dbname;host=$dbserv;port=$dbport;mysql_ssl=1;mysql_get_server_pubkey=1", $user, $pass, $dbh_props);
	$this->{dbh} = $dbh;

	$this->{cache} = new Everything::NodeCache($this);
	$this->{dbname} = $dbname;
	$this->{staticNodetypes} = $Everything::CONF->static_nodetypes;

	$this->{cache}->clearSessionCache;

	# NB: hydration (loading the committed core-node bundle into the worker cache)
	# is NOT done here. It is a web-request optimization loaded from the web boot
	# path (app.psgi) per worker, so the cron/batch scripts and the test suite --
	# which boot through here too -- keep their lean caches. See #4423/#4439.

	return $this;
}


#############################################################################
#	Sub
#		getDatabaseHandle
#
#	Purpose
#		This returns the DBI connection to the database.  This can be used
#		to do raw database queries.  Unless you are doing something very
#		specific, you shouldn't need to access this.
#
#	Returns
#		The DBI database connection for this NodeBase.
#
sub getDatabaseHandle
{
	my ($this) = @_;

	return $this->{dbh};
}


#############################################################################
#	Sub
#		getCache
#
#	Purpose
#		This returns the NodeCache object that we are using to cache
#		nodes.  In general, you should never need to access the cache
#		directly.  This is more for maintenance type stuff (you want to
#		check the cache size, etc).
#
#	Returns
#		A reference to the NodeCache object
#
sub getCache
{
	my ($this) = @_;

	return $this->{cache};
}


#############################################################################
#	Sub
#		executeQuery
#
#	Purpose
#		Runs the given query string doing automatic logging as desired. When the database
#		picks it to end a deadlock it's tried again, unless it's part of a transaction:
#		then all of the transaction is gone, and only what began it can start over.
#
#	Parameters
#		query - the sql to run
#		bind - optional arrayref of values for the '?' placeholders in it
#
#	Returns
#		The return value of the "do" function.
#
sub executeQuery
{
	my ($this, $query, $bind) = @_;

	my $dbh = $this->{dbh};

	foreach my $tries_left (reverse 0..2)
	{
		my $result = eval { $dbh->do($query, undef, @{$bind || []}) };
		return $result if defined $result;

		my $error = $@;
		next if $tries_left && ($dbh->err // 0) == 1213 && $dbh->{AutoCommit};
		die $error if $error;
		return;
	}
	return;
}

#############################################################################
#	Sub
#		sqlDelete
#
#	Purpose
#		Quickie wrapper for deleting a row from a specified table.
#
#	Parameters
#		from - the sql table to delete the row from
#		where - what the sql query should match when deleting.
#		bind - optional arrayref of values for the '?' placeholders in where
#
#	Returns
#		0 (false) if the sql command fails, 1 (true) if successful.
#
sub sqlDelete
{
	my ($this, $from, $where, $bind) = @_;

	$where or return;

	my $sql = "DELETE LOW_PRIORITY FROM $from WHERE $where";
	return $this->executeQuery($sql, $bind);
}


#############################################################################
#	Sub
#		sqlSelect
#
#	Purpose
#		Select specific fields from a single record.  If you need multiple
#		records, use sqlSelectMany.
#
#	Parameters
#		select - what colums to return from the select (ie "*")
#		from - the table to do the select on
#		where - the search criteria
#		other - any other sql options thay you may wan to pass
#		bind - optional arrayref of values for the '?' placeholders
#
#	Returns
#		An array of values from the specified fields in $select.  If
#		there is only one field, the return will be that value, not an
#		array.  Undef if no matches in the sql select.
#
sub sqlSelect
{
	my($this, $select, $from, $where, $other, $bind) = @_;
	my $cursor = $this->sqlSelectMany($select, $from, $where, $other, $bind);
	my @result;
	
	return if(not defined $cursor);

	@result = $cursor->fetchrow();
	$cursor->finish();
	
	return $result[0] if(scalar @result == 1);
	return @result;
}


#############################################################################
#	Sub
#		sqlSelectMany
#
#	Purpose
#		A general wrapper function for a standard SQL select command.
#		This returns the DBI cursor.
#
#	Parameters
#		select - what colums to return from the select (ie "*")
#		from - the table to do the select on
#		where - the search criteria
#		other - any other sql options thay you may wan to pass
#		bind - optional arrayref of values for the '?' placeholders
#
#	Returns
#		The sql cursor of the select.  Call fetchrow() on it to get
#		the selected rows.  undef if error.
#
sub sqlSelectMany
{
	my($this, $select, $from, $where, $other, $bind) = @_;

	my $sql="SELECT $select ";
	$sql .= "FROM $from " if $from;
	$sql .= "WHERE $where " if $where;
	$sql .= "$other" if $other;

	my $cursor = $this->{dbh}->prepare($sql);
	# Optional bind params for '?' placeholders (5th arg, an arrayref). Guarded so the ~160
	# existing 4-arg callers stay byte-identical: execute() with no args unless a real arrayref
	# is passed. Callers that DID pass binds (e.g. my_achievements) were silently unbound before
	# -- the '?' bound to NULL and matched nothing (#4516).
	my $result = $cursor->execute(ref($bind) eq 'ARRAY' ? @$bind : ());

	return $cursor if($result);
	return;
}


#############################################################################
#	Sub
#		sqlSelectHashref
#
#	Purpose
#		Grab one row from a table and return it as a hash.  This just grabs
#		the first row from the select and returns it as a hash.  If you
#		want more than the first row, call sqlSelectMany and retrieve them
#		yourself.  This is basically a quickie for getting a single row.
#		
#	Parameters
#		select - what colums to return from the select (ie "*")
#		from - the table to do the select on
#		where - the search criteria
#		other - any other sql options thay you may wan to pass
#		bind - optional arrayref of values for the '?' placeholders
#
#	Returns
#		A hashref to the row that matches the query.  undef if no match.
#	
sub sqlSelectHashref
{
	my ($this, $select, $from, $where, $other, $bind) = @_;
	my $cursor = $this->sqlSelectMany($select, $from, $where, $other, $bind);
	my $hash;
	
	if(defined $cursor)
	{
		$hash = $cursor->fetchrow_hashref();
		$cursor->finish();
	}

	return $hash;
}


#############################################################################
#	Sub
#		sqlUpdate
#
#	Purpose
#		Wrapper for sql update command.
#
#	Parameters
#		table - the sql table to udpate
#		data - a hash reference that contains the fields and their values
#			that will be changed.
#		where - the string that contains the constraints as to which rows
#			will be updated.
#		bind - optional arrayref of values for the '?' placeholders in where
#
#	Returns
#		Number of rows affected (true if something happened, false if
#		nothing was changed).
#
sub sqlUpdate
{
	my($this, $table, $data, $where, $bind) = @_;
	my $sql = "UPDATE $table SET";

	return unless keys %$data;

	foreach (keys %$data)
	{
		if (/^-/)
		{
			# If the parameter name starts with a '-', we need to treat
			# the value as a literal value (don't quote it).
			s/^-//;
			$sql .= "\n  $_" . ' = ' . $$data{'-' . $_} . ',';
		}
		else
		{
			# We need to quote the value
			$sql .= "\n  $_" . ' = ' . $this->{dbh}->quote($$data{$_}) . ',';
		}
	}

	chop($sql);

	$sql .= "\nWHERE $where\n" if $where;

	my $result = $this->executeQuery($sql, $bind);
	return $result if($result);
	Everything::printErr("sqlUpdate failed:\n $sql\n");
        return 0;
}


#############################################################################
#	Sub
#		sqlInsert
#
#	Purpose
#		Wrapper for the sql insert command.
#
#	Parameters
#		table - string name of the sql table to add the new row
#		data - a hash reference that contains the fieldname => value
#			pairs.  If the fieldname starts with a '-', the value is
#			treated as a literal value and thus not quoted/escaped.
#
#	Returns
#		true if successful, false otherwise.
#
sub sqlInsert
{
	my ($this, $table, $data, $updateData) = @_;
	my ($names, $values, $updateSql) = ('', '', '');

	foreach (keys %$data)
	{
		if (/^-/)
		{
			$values .= "\n  " . $$data{$_} . ','; s/^-//;
		}
		else
		{
			$values .= "\n  " . $this->{dbh}->quote($$data{$_}) . ',';
		}

		$names .= "$_,";
	}

	chop($names);
	chop($values);

	if ($updateData) {
		$updateSql = "\nON DUPLICATE KEY UPDATE";
		foreach my $updateName (keys %$updateData)
		{
			my $updateValue = $$updateData{$updateName};
			if ($updateName =~ m/^-/)
			{
				$updateName =~ s/^-//;
			}
			else
			{
				$updateValue = $this->{dbh}->quote($updateValue);
			}
			$updateSql .= "\n  $updateName = $updateValue,";
		}
		chop $updateSql;
	}

	my $sql = "INSERT INTO $table ($names) VALUES($values)$updateSql\n";
	my $result = $this->executeQuery($sql);
	return $result if($result);

	Everything::printErr("sqlInsert failed:\n $sql");
	return 0;
}


#############################################################################
#	Sub
#		getNode
#
#	Purpose
#		Get a node by title and type.  This only returns the first match. 
#		To get all matches, use	getNodeWhere which returns an array.
#
#	Parameters
#		$title - the title or numeric ID of the node
#		$TYPE - the nodetype hash of the node, or the title of the type.
#
#	Returns
#		A node hashref if a node is found.  undef otherwise.
#
sub getNode
{
	my ($this, $title, $TYPE, $selectop) = @_;
	my $NODE;
	return if !$title || (ref $title && !Scalar::Util::blessed($title));   # a title is text

	if (not $TYPE and $title =~ /^\d+$/) {
		return $this->getNodeById($title, $selectop);
	}

	if(defined $TYPE)
	{
		$TYPE = $this->getType($TYPE) unless(UNIVERSAL::isa($TYPE,'HASH'));
	}

	$selectop ||= '';

	if($selectop ne 'nocache')
	{
		$NODE = $this->{cache}->getCachedNodeByName($title, $$TYPE{title});
		return $NODE if (defined $NODE);
	}

	if ($selectop eq 'light') {
		$NODE = $this->sqlSelectHashref('*', 'node', 'title=' . $this->{dbh}->quote($title) . ' and type_nodetype=' . $$TYPE{node_id});
		return $NODE;
	}


	# If it looks like there's a double encoded character, try looking up both this title and the title
	#  with an additional decode
	my $WHERE;
	if ($title !~ /%/) {
		$WHERE = { 'title' => $title };
	} else {
		# URL-decode the title for the fallback lookup. Replaces CGI::unescape
		# (CGI is no longer loaded): '+' -> space, then %XX -> char, matching
		# CGI's exact behaviour.
		(my $decoded_title = $title) =~ tr/+/ /;
		$decoded_title =~ s/%([0-9a-fA-F]{2})/chr(hex($1))/ge;
		$WHERE = { 'title' => [ $title, $decoded_title ] };
	}

	if ($selectop eq 'nocache')
	{
		($NODE) = $this->getNodeWhere($WHERE, $TYPE);
		return $NODE;
	}

	# Find the id, read the version, then read the node's rows by id: the version has to be read
	# before the rows, for the cache stamp (see NodeCache::cacheNode).
	my $node_id = $this->sqlSelect('node_id', 'node', $this->genWhereString($WHERE, $TYPE));
	return $NODE unless $node_id;    # undef, as before: not an empty list, which would shift a hash built from this call
	my $version = $this->{cache}->peekGlobalVersion($node_id);
	($NODE) = $this->getNodeWhere({ 'node_id' => $node_id }, $TYPE);

	if(defined $NODE)
	{
		my $perm = 0;
		my $type_title = $$NODE{type}{title};
		$perm = 1 if exists $Everything::CONF->static_cache->{$type_title}
		          || exists $Everything::CONF->permanent_cache->{$type_title};
		$this->{cache}->cacheNode($NODE, $perm, $version);
	}

	return $NODE;
}


#############################################################################
#	Sub
#		getNodeById
#
#	Purpose
#		This takes a node id or node hash reference (all we need is the id)
#		and loads the node into a hash by attaching the other table data.
#
#		If the node is a group node, the group members will be added to
#		the "group" key in the hash.
#
#	Parameters
#		N - either an integer node Id, or a reference to a node hash.
#		selectop - either "force", "light", or "".  If set to "force", this
#			will do the work even if the node is cached.  If set to "light"
#			it just attaches the nodetype hash to the node.  If "" or null,
#			it resolves nodegroup stuff and attaches the extra table data.
#
#	Returns
#		A node hash reference.  False if failure.
#
sub getNodeById
{
	my ($this, $N, $selectop) = @_;
	my $groupTable;
	my $NODETYPE;
	my $NODE;
	my $table;
	my $cachedNode;
	return unless $N;
	$selectop ||= '';
	# Check for -1 using string comparison to avoid warnings on non-numeric input
	return -1 if $N eq '-1';
	$N = $this->getId($N);
	# Validate that N is numeric before converting to int
	return unless defined $N && $N =~ /^-?\d+$/;
	$N = int($N);
	return unless $N;

	if($selectop ne 'nocache')
	{
		# See if we have this node cached already
		$cachedNode = $this->{cache}->getCachedNodeById($N);
		return $cachedNode unless ($selectop eq 'force' or not $cachedNode);
	}

	# Read the version before the rows, for the cache stamp (see NodeCache::cacheNode).
	my $version;
	$version = $this->{cache}->peekGlobalVersion($N) if $selectop ne 'nocache' and $selectop ne 'light';

	$NODE = $this->sqlSelectHashref('*', 'node', "node_id=$N");
	return if(not defined $NODE);

	$NODETYPE = $this->getType($$NODE{type_nodetype});
	if (not defined $NODETYPE or $NODETYPE == -1) {
		Everything::Log->to_file(
			"Node $$NODE{title} (#$$NODE{node_id}) has a bad nodetype #$$NODE{type_nodetype}."
			. '  This can\'t end well.'
		);
		return if not defined $NODETYPE;
	}

	# Wire up the node's nodetype
	$$NODE{type} = $NODETYPE;

	if ($selectop eq 'light')
	{
		# Note that we do not cache the node.  We don't want to cache a
		# node that does not have its table data (its not complete).
		return $NODE;
	}

	# Get the rest of the info for this node
	$this->constructNode($NODE);

	# Fill out the group in the node, if its a group node.
	$this->loadGroupNodeIDs($NODE);

	# Store this node in the cache.

	if($selectop ne 'nocache')
	{
		my $perm = 0;
		my $type_title = $$NODE{type}{title};
		$perm = 1 if exists $Everything::CONF->static_cache->{$type_title}
		          || exists $Everything::CONF->permanent_cache->{$type_title};

		$this->{cache}->cacheNode($NODE, $perm, $version);
	}

	return $NODE;
}


#############################################################################
#	Sub
#		loadGroupNodeIDs
#
#	Purpose
#		A group nodetype has zero or more nodes in its group.  This
#		will get the node ids from the group, and store them in the
#		'group' key of the node hash.
#
#	Parameters
#		$NODE - the group node to load node IDs for.  If the given
#			node is not a group node, this will do nothing.
#
sub loadGroupNodeIDs
{
	my ($this, $NODE, $hash, $recursive) = @_;
	my $groupTable;

	# If this node is a group node, add the nodes in its group to its array.
	if ($groupTable = $this->isGroup($$NODE{type}))
	{
		my $cursor;
		my $nid;

		if(not defined $$NODE{group})
		{
			$cursor = $this->sqlSelectMany('node_id', $groupTable,
				$groupTable . "_id=$$NODE{node_id}", 'ORDER BY orderby');
		
			while($nid = $cursor->fetchrow)
			{
				push @{ $$NODE{group} }, $nid;
			}

			$cursor->finish();
		}
	}

	return;
}


#############################################################################
#	Sub
#		getNodeWhere
#
#	Purpose
#		Get a list of NODE hashes.  This constructs a complete node.
#
#	Parameters
#		$WHERE - a hash reference to fieldname/value pairs on which to
#			restrict the select.
#		$TYPE - the nodetype to search.  If this is not given, this
#			will only search the fields on the "node" table since
#			without a nodetype we don't know what other tables to join
#			on.
#		$orderby - the field in which to order the results.
#
#	Returns
#		An array of integer node id's that match the query.
#
sub getNodeWhere
{
	my ($this, $WHERE, $TYPE, $orderby) = @_;
	my $NODE;
	my @nodelist;
	my $cursor;

	$cursor = $this->getNodeCursor($WHERE, $TYPE, $orderby);

	if(defined $cursor)
	{
		while($NODE = $cursor->fetchrow_hashref)
		{
			# NOTE: This duplicates some stuff from getNodeById().  The
			# reason that we don't call getNodeById here is pure
			# performance.  We already have the entire hash.  We just
			# need the type and any group info.  Calling getNodeById
			# would result in two extra sql queries that we don't need.

			# Attach the type to the node
			$$NODE{type} = $this->getType($$NODE{type_nodetype});

			# Fill out the group, if its a group node.
			$this->loadGroupNodeIDs($NODE);

			push @nodelist, $NODE;
		}

		$cursor->finish();
	}

	return @nodelist;
}


#############################################################################
#	Sub
#		selectNodeWhere
#
#	Purpose
#		Retrieves node id's that match the given query.
#
#	Parameters
#		$WHERE - a hash reference to fieldname/value pairs on which to
#			restrict the select.
#		$TYPE - the nodetype to search.  If this is not given, this
#			will only search the fields on the "node" table since
#			without a nodetype we don't know what other tables to join
#			on.
#		$orderby - the field in which to order the results.
#		$nodeTableOnly - (performance enhancement) Set to 1 (true) if the
#			search fields are only in the node table.  This prevents the
#			database from having to do table joins when they are not needed.
#			Note that if this is turned on you will not get "complete" nodes,
#			just the data from the "node" table.
#
#	Returns
#		A refernce to an array that contains the node ids that match.
#		Undef if no matches.
#
sub selectNodeWhere
{
	my ($this, $WHERE, $TYPE, $orderby, $nodeTableOnly) = @_;
	my $cursor;
	my $select;
	my @nodelist;
	my $node_id;

	$cursor = $this->getNodeCursor($WHERE, $TYPE, $orderby, $nodeTableOnly);

	if((defined $cursor) && ($cursor->execute()))
	{
		while (($node_id) = $cursor->fetchrow) 
		{
			push @nodelist, $node_id; 
		}
		
		$cursor->finish();
	}

	return unless(@nodelist);
	
	return \@nodelist;
}


#############################################################################
#	Sub
#		getNodeCursor
#
#	Purpose
#		This returns the sql cursor for node matches.  Users of this object
#		can call this directly for specific searches, but the more general
#		functions selectNodeWhere() and getNodeWhere() should be used for
#		most cases.
#
#	Parameters
#		$WHERE - a hash reference to fieldname/value pairs on which to
#			restrict the select.
#		$TYPE - the nodetype to search.  If this is not given, this
#			will only search the fields on the "node" table since
#			without a nodetype we don't know what other tables to join
#			on.
#		$orderby - the field in which to order the results.
#		$nodeTableOnly - (performance enhancement) Set to 1 (true) if the
#			search fields are only in the node table.  This prevents the
#			database from having to do table joins when they are not needed.
#			Note that if this is turned on you will not get "complete" nodes,
#			just the data from the "node" table.
#
#	Returns
#		The sql cursor from the "select".  undef if their was an error
#		in the search or no matches.  The caller is responsible for calling
#		finish() on the cursor.
#		
sub getNodeCursor
{
	my ($this, $WHERE, $TYPE, $orderby, $nodeTableOnly) = @_;
	my $cursor;
	my $select;

	$nodeTableOnly ||= 0;

	$TYPE = $this->getType($TYPE) if((defined $TYPE) && (!UNIVERSAL::isa($TYPE,'HASH')));

	my $wherestr = $this->genWhereString($WHERE, $TYPE, $orderby);

	# We need to generate an sql join command that has the potential
	# to join on multiple tables.  This way the SQL engine does the
	# search for us.
	$select = 'SELECT * FROM node';

	# Now we need to join on the appropriate tables.
	if((! $nodeTableOnly) && (defined $TYPE) && (ref $$TYPE{tableArray}))
	{
		my $tableArray = $$TYPE{tableArray};

		foreach my $table (@$tableArray)
		{
			$select .= " LEFT OUTER JOIN $table ON node_id=" . $table . '_id';
		}
	}

	$select .= ' WHERE ' . $wherestr if($wherestr);

	if ($select eq 'SELECT * FROM node')
	{
		Everything::Log->to_file('getNodeCursor() tried to evaluate a stupid query: ' . $select);
		return;
	}

	#$select .= " FOR UPDATE" if $this->{dbh}->{AutoCommit} == 0;

	$cursor = $this->{dbh}->prepare($select);
	my $result = $cursor->execute();

	return $cursor if($result);
	return;
}


#############################################################################
#	Sub
#		constructNode
#
#	Purpose
#		Given a hash that contains a row of data from the 'node' table,
#		get its type and "join" on the appropriate tables.  This function
#		is designed to work in conjuction with simple queries that only
#		search the node table, but then want a complete node.  (ie do a
#		search on the node table, find something, now we want the complete
#		node).
#
#	Parameters
#		$NODE - the incomplete node that should be filled out.
sub constructNode
{
	my ($this, $NODE) = @_;
	my $TYPE = $this->getType($$NODE{type_nodetype});
	my $cursor;
	my $NODEDATA;

	return 0 unless((defined $TYPE) && (ref $$TYPE{tableArray}));

	$cursor = $this->getNodeCursor({-node_id => $$NODE{node_id}}, $TYPE);

	return 0 if(not defined $cursor);

	$NODEDATA = $cursor->fetchrow_hashref();
	$cursor->finish();

	@$NODE{keys %$NODEDATA} = values %$NODEDATA;

	# Make sure each field is at least defined to be nothing.
	foreach (keys %$NODE)
	{
		$$NODE{$_} = '' unless defined ($$NODE{$_});
	}

	return 1;
}

#############################################################################
#	Sub
#		updateLockedNode
#
#	Purpose
#		Get a fresh copy of a node from the database, locking it
#		from updates, change some values, then update the node.
#
#	Parameters
#		$NODE - the node to update
#		$USER - the user attempting to update this node (used for
#			authorization)
#		$CODE - a coderef to the actions to perform on the $NODE
#			where the node as read from the databsae is passed in
#			as an argument
#
#	Returns
#		True if successful, false otherwise.
#
sub updateLockedNode
{
	my ($this, $NODELIST, $USER, $CODE) = @_;
	my @freshNodes;

	if (ref $NODELIST ne 'ARRAY') {
		$NODELIST = [ $NODELIST ];
	}

	my @node_id_list =
		map { int $this->getId($_) } @$NODELIST;

	my $updateSub = sub {
		# Grab a fresh copy of each node, locking the nodes' DB rows.
		@freshNodes = map { $this->getNodeById($_, 'force') } @node_id_list;
		# Only proceed if we can update all locked nodes
		return if grep { !$this->canUpdateNode($USER, $_) } @freshNodes;

		&$CODE(@freshNodes);
		map { $this->updateNode($_, $USER) } @freshNodes;
		return 1;
	};

	my $success = $this->transactionWrap($updateSub);
	return 1 if $success;
	my $errorNodes =
			join(', ', map { $_->{title} . '(' . $_->{node_id} . ')' } @freshNodes);
	Everything::Log->to_file(
		"Attempt to do a locked update on $errorNodes failed!\n$@"
	);
	return 0;

}

#############################################################################
#	Sub
#		transactionWrap
#
#	Purpose
#		Executes some code wrapped in a SQL transaction, automatically
#		retrying on failures.
#
#	Parameters
#		$CODE - coderef to the code to run
#		$commitTries (optional) - number of times to try to run the code
#			before giving up
#
#	Returns
#		True if successful, false otherwise ($@ will contain the error)
#
sub transactionWrap
{
	my ($this, $CODE, $commitTries) = @_;
	my ($committed, $commitTriesLeft) = (0, 5);
	# By saving AutoCommit, calls to this funciton can be nested, although
	#  that could mean a long-lived transaction.  Abuse with caution.
	my $savedAutoCommit = $this->{dbh}->{AutoCommit};
	my $savedRaiseError = $this->{dbh}->{RaiseError};
	my $accumulatedErrors = '';

	$this->{dbh}->{AutoCommit} = 0;
	$this->{dbh}->{RaiseError} = 1;
	$commitTriesLeft = $commitTries if ($commitTries && $commitTries > 0);

	while (!$committed && $commitTriesLeft) {

		$commitTriesLeft -= 1;

		my $commitfailure = 0;

		try {
			eval {
				&$CODE;
				$this->{dbh}->commit;
				$committed = 1;
			} or do {
				$commitfailure = 1;
				$accumulatedErrors .= "Error $commitTriesLeft: " . $@ . "\n";
			}
		} catch {
			$commitfailure = 1;
			$accumulatedErrors .= "Error $commitTriesLeft: $_\n";
		};

		if($commitfailure)
		{
			$this->{dbh}->rollback();
		}
	}

	$this->{dbh}->{RaiseError} = $savedRaiseError;
	$this->{dbh}->{AutoCommit} = $savedAutoCommit;
	local $@ = $accumulatedErrors;
	return $committed;
}


#############################################################################
#	Sub
#		closeTransaction
#
#	Purpose
#		Should generally be a nop, but is called to insure transactions are
#		closed so they don't propogate past a pageload
#
#	Returns
#		Nothing
#
sub closeTransaction
{
	my ($this) = @_;

	# Prevent AutoCommit mistakes from propgating, creating weird superlong transactions
	if (!$this->{dbh}->{AutoCommit}) {
		Everything::Log->to_file('AutoCommit was left off after the last page served.');
		# Whatever left it open didn't finish. Turning AutoCommit on would commit the half it did.
		eval { $this->{dbh}->rollback; 1 } or Everything::Log->to_file("Rollback failed: $@");
		$this->{dbh}->{AutoCommit} = 1;
	}

	return;
}

#############################################################################
#	Sub
#		updateNode
#
#	Purpose
#		Update the given node in the database.
#
#	Parameters
#		$NODE - the node to update
#		$USER - the user attempting to update this node (used for
#			authorization)
#		$light - used by Everything::Settings->save, don't update document table or a member's balances
#
#	Returns
#		True if successful, false otherwise.
#
sub updateNode
{
	my ($this, $NODE, $USER, $light, $skip_maintenance) = @_;
	my %VALUES;
	my $tableArray;

	$this->getRef($NODE);
	return 0 unless ($this->canUpdateNode($USER, $NODE)); 

	# We extract the values from the node for each table that it joins
	# on and update each table individually.
	my $ORIGINAL_NODE = $this->getNodeById($NODE->{node_id},'nocache');

	# Copy tableArray to avoid mutating the cached TYPE object
	# The original reference is shared across requests in mod_perl
	$tableArray = [@{$$NODE{type}{tableArray} || []}];

	# The node table is assumed, so its not in the "joined" table array.
	# However, for this update, we need to add it.
	push @$tableArray, 'node';

	my $fieldHash = $this->getFieldsHash($tableArray);
	my %tableList = (); # So we only update tables as required


	foreach my $table (keys %$fieldHash)
	{
		next if $light and $table eq 'document';

		foreach my $ordinal (keys %{$fieldHash->{$table}})
		{

			my $field = $fieldHash->{$table}->{$ordinal}->{COLUMN_NAME};

			# we don't want to chance mucking with the primary key
			next if $field eq $table . '_id';
			# columns with their own dedicated writer: keep the caller's copy in step with the
			# database instead of writing the copy's (possibly stale) value
			if (($UPDATE_NEVER_WRITES{$table} || {})->{$field})
			{
				$NODE->{$field} = $ORIGINAL_NODE->{$field} if UNIVERSAL::isa($ORIGINAL_NODE, 'HASH');
				next;
			}
			next if ($light || $leave_balances) && ($BALANCES{$table} || {})->{$field};
			# don't write a value if we haven't changed it since we read the node
			if(UNIVERSAL::isa($ORIGINAL_NODE,'HASH') and eq_deeply($ORIGINAL_NODE->{$field}, $NODE->{$field}))
			{
				next;
			}

			# don't allow prohibited duplicate titles, but do allow case changes
			if ($field eq 'title' && $$NODE{type}{restrictdupes}
				&& $this->sqlSelect('node_id', 'node',
					'title='.$this->quote($$NODE{$field})
					.' AND type_nodetype=' . int($$NODE{type_nodetype} // 0) . ' AND node_id!=' . int($$NODE{node_id} // 0)))
			{
				$NODE->{title} = $ORIGINAL_NODE->{title};
				next;
			}

			if (exists $$NODE{$field})
			{
				my $value = $$NODE{$field};

				# MySQL 8.4 strict mode rejects a non-numeric string (e.g. a
				# stray '' or ' ' from VARS/params/legacy data) for an integer
				# column, where older MySQL silently coerced it to 0. Restore
				# that lenient coercion at the write layer so the whole class of
				# "Incorrect integer value" failures can't crash a request.
				my $dtype = $fieldHash->{$table}->{$ordinal}->{DATA_TYPE} || '';
				if ($dtype =~ /^(?:tinyint|smallint|mediumint|int|bigint)$/i
					&& defined $value && $value !~ /^-?\d+$/)
				{
					# parse a leading integer MySQL-style, else 0 (no numeric warnings)
					my ($n) = $value =~ /^\s*(-?\d+)/;
					$value = defined $n ? $n + 0 : 0;
				}

				my $qualified_column =
				  $this->{dbh}->quote_identifier(undef, undef, $table, $field);
				$VALUES{$qualified_column} = $value;
				$tableList{$table} = 1;
			}

		}

	}

	# We are done with tableArray.  Remove the "node" table that we put on
	pop @$tableArray;

	# If no fields have been updated, don't update node
	if (scalar keys %VALUES > 0) {

		my $tableListStr = join(', ', keys %tableList);
		my $updateList =
			join(
				"\n\t\t,"
				, map {$_ . ' = ' . $this->{dbh}->quote($VALUES{$_}) }
					keys %VALUES
			);
		my $whereStr =
			join("\n\t\tAND "
				, map {$_ . '_id = ' . $$NODE{node_id} } keys %tableList
			);
		my $sqlString = qq|UPDATE $tableListStr SET $updateList WHERE $whereStr|;

		$this->executeQuery($sqlString);

		# Bump the version so every worker reloads the node, and keep this copy as this worker's
		# cached one if no other change landed since it was stamped (else it's dropped and reloaded).
		$this->{cache}->bumpVersionAndRecache($NODE);

		my $was = UNIVERSAL::isa($ORIGINAL_NODE, 'HASH') ? $ORIGINAL_NODE->{title} : undef;
		Everything::Search->change_title($$NODE{node_id}, $was, $$NODE{title})
			if defined $was && $was ne ($$NODE{title} // '') && Everything::Search->lists($$NODE{type}{title});
	}
	$ORIGINAL_NODE = undef;

	# This node has just been updated.  Do any maintenance if needed.
	$this->nodeMaintenance($NODE, 'update') unless $skip_maintenance;

	return 1;
}

# updateNode for a member, without writing their GP, experience or votes left
sub update_node_except_balances
{
	my ($this, @args) = @_;
	local $leave_balances = 1;
	return $this->updateNode(@args);
}

############################################################################
#	sub
#		replaceNode
#
#	purpose
#		given insertNode information, test whether or not the node is there
#		if it is, update it, otherwise insert the node as new
#
sub replaceNode {
	my ($this, $title, $TYPE, $USER, $NODEDATA, $skip_maintenance) = @_;

	if (my $N = $this->getNode($title, $TYPE)) {
		if ($this->canUpdateNode($USER,$N)) {
			@$N{keys %$NODEDATA} = values %$NODEDATA if $NODEDATA;
			$this->updateNode($N, $USER, undef, $skip_maintenance);
		}
	} else {
		$this->insertNode($title, $TYPE, $USER, $NODEDATA, $skip_maintenance);
	}

	return;
}


#############################################################################
#	Sub
#		insertNode
#
#	Purpose
#		Insert a new node into the tables.
#
#	Parameters
#		title - the string title of the node
#		TYPE - the hash of the type that we want to insert
#		USER - the user trying to do this (used for authorization)
#		DATA - the fields/values of the node to set.
#
#	Returns
#		The id of the node inserted, or false if error (sql problem, node
#		already exists).
#
sub insertNode
{
	my ($this, $title, $TYPE, $USER, $NODEDATA, $skip_maintenance) = @_;
	my $tableArray;
	my $NODE;


	$TYPE = $this->getType($TYPE) unless (ref $TYPE);

	unless ($this->canCreateNode($USER, $TYPE))
	{
		Everything::printErr(
			"$$USER{title} not allowed to create this type of node!");
		return 0;
	}

	if ($$TYPE{restrictdupes})
	{
		# Check to see if we already have a node of this title.
		my $DUPELIST = $this->sqlSelect('*', 'node', 'title=' .
			$this->quote($title) . ' && type_nodetype=' . $$TYPE{node_id});

		if ($DUPELIST)
		{
			# A node of this name already exists and restrict dupes is
			# on for this nodetype.  Don't do anything
			return 0;
		}
	}

	$this->sqlInsert('node', 
			{title => $title, 
			type_nodetype => $$TYPE{node_id}, 
			author_user => $this->getId($USER), 
			hits => 0,
			-createtime => 'now()'}); 



	# Get the id of the node that we just inserted.
	my ($node_id) = $this->sqlSelect('LAST_INSERT_ID()');


	#this is for the hits table
	$this->sqlInsert('hits', {node_id => $node_id, hits => 0}); 

	# Now go and insert the appropriate rows in the other tables that
	# make up this nodetype;
	$tableArray = $$TYPE{tableArray};
	foreach my $table (@$tableArray)
	{
		$this->sqlInsert($table, { $table . '_id' => $node_id });
	}

	$NODE = $this->getNodeById($node_id, 'force');

	Everything::Search->add_title($node_id, $title) if Everything::Search->lists($$TYPE{title});

	# This node has just been created.  Do any maintenance if needed.
	# We do this here before calling updateNode below to make sure that
	# the 'created' routines are executed before any 'update' routines.
	$this->nodeMaintenance($NODE, 'create') unless $skip_maintenance;

	if ($NODEDATA)
	{
		# updateNode leaves %UPDATE_NEVER_WRITES columns alone, so set any of those given for this
		# new node directly first (updateNode then keeps the copy in step with them).
		my %node_tables = map { $_ => 1 } @{$NODE->{type}{tableArray} || []};
		foreach my $table (grep { $node_tables{$_} } keys %UPDATE_NEVER_WRITES)
		{
			my %set = map { $_ => $NODEDATA->{$_} } grep { exists $NODEDATA->{$_} } keys %{$UPDATE_NEVER_WRITES{$table}};
			$this->sqlUpdate($table, \%set, "${table}_id=" . int($node_id)) if %set;
		}

		@$NODE{keys %$NODEDATA} = values %$NODEDATA;
		$this->updateNode($NODE, $USER, undef, $skip_maintenance); 
	}

	return $node_id;
}

#######################################################################
#   sub
#       tombstoneNode
#
#   purpose
#       save a soon-to-be-nuked node to the tomb table, so that
#       if we ever need to restore it, we can
#       $USER is the one deleting it, recorded as killa_user
#
#   returns
#       true if the copy was stored. A node deleted before (and brought back)
#       may still have an older tomb row; this copy replaces it.
#
sub tombstoneNode {
    my ($this, $NODE, $USER) = @_;

    my %N = %{ $NODE };  #create a copy of the node hash;
    my %data = %N;

    $N{killa_user} = $this->getId($USER);

    my @fields = $this->getFields('tomb');
    foreach (@fields) { delete $data{$_} if exists $data{$_} }
    foreach (keys %data) {
        delete $N{$_};
    }
    delete $data{type};
    delete @data{ $this->tomb_never_stores($N{type_nodetype}) };

    use Data::Dumper;
    $N{data} = Data::Dumper->Dump([\%data]);
    my %replace = map { $_ => $N{$_} } grep { $_ ne 'node_id' } keys %N;
    return $this->sqlInsert('tomb', \%N, \%replace) ? 1 : 0;
}

# The fields a tomb copy of this nodetype leaves out (@TOMB_NEVER_STORES_ANY, %TOMB_NEVER_STORES).
sub tomb_never_stores {
    my ($this, $TYPE) = @_;
    my $tables = $this->getNodetypeTables($TYPE) || [];
    return (@TOMB_NEVER_STORES_ANY, map { @{ $TOMB_NEVER_STORES{$_} || [] } } @$tables);
}


#############################################################################
#	Sub
#		nukeNode
#
#	Purpose
#		Given a node, delete it and all of its associated table data.
#		If it is a group node, this will also clean out all of its
#		entries in its group table.
#
#	Parameters
#		$NODE - the node in which we wish to delete
#		$USER - the user trying to do this (used for authorization, and recorded
#			as the one who deleted it unless $KILLA is given)
#		$NOTOMB - true to keep no tomb copy
#		$skip_maintenance - true to skip the type's delete maintenance
#		$KILLA - optional: the person recorded as deleting it, when the caller has
#			already checked their permission and authorizes the delete as the
#			superuser (-1), e.g. a member deleting their own draft. Interim: goes
#			away once Node::draft owns its delete (docs/orm-migration-plan.md,
#			"Node deletion")
#
#	Returns
#		True if successful, false otherwise.
#
sub nukeNode
{
	my ($this, $NODE, $USER, $NOTOMB, $skip_maintenance, $KILLA) = @_;
	my $tableArray;
	my $result = 0;
	my $groupTable;

	$this->getRef($NODE, $USER);

	return unless ($this->canDeleteNode($USER, $NODE));

	# Never delete a node whose copy couldn't be stored. Production's handle
	# doesn't die on a failed write, so check the result.
	unless ($NOTOMB)
	{
		return 0 unless $this->tombstoneNode($NODE, $KILLA // $USER);
	}

	# This node is about to be deleted.  Do any maintenance if needed.
	$this->nodeMaintenance($NODE, 'delete') unless $skip_maintenance;

	# Delete this node from the cache that we keep.
	$this->{cache}->incrementGlobalVersion($NODE);
	$this->{cache}->removeNode($NODE);

	# Copy tableArray to avoid mutating the cached TYPE object
	# The original reference is shared across requests in mod_perl
	$tableArray = [@{$$NODE{type}{tableArray} || []}];

	push @$tableArray, 'node';  # the node table is not in there.

	foreach my $table (@$tableArray)
	{
		my $sql = "DELETE FROM $table WHERE " . $table . "_id=$$NODE{node_id}";
		$result += $this->executeQuery($sql);
	}

	pop @$tableArray; # remove the implied "node" that we put on

	# Remove all links that go from or to this node that we are deleting
	$this->executeQuery("DELETE LOW_PRIORITY FROM links WHERE to_node=$$NODE{node_id}");

	$this->executeQuery("DELETE LOW_PRIORITY FROM links WHERE from_node=$$NODE{node_id}");

	# If this node is a group node, we will remove all of its members
	# from the group table.
	if($groupTable = $this->isGroup($$NODE{type}))
	{
		# Remove all group entries for this group node
		$this->executeQuery("DELETE FROM $groupTable WHERE $groupTable"."_id=$$NODE{node_id}");
	}

	$this->executeQuery("DELETE FROM nodegroup WHERE node_id=$$NODE{node_id}");
	Everything::Search->remove_title($$NODE{node_id}, $$NODE{title});

	# Again, now that it's gone: a worker that reloaded it before the rows were deleted has the latest version
	$this->{cache}->incrementGlobalVersion($NODE);

	# This will be zero if nothing was deleted from the tables.
	return $result;
}


#############################################################################
#	Sub
#		resurrect_refusal
#
#	Purpose
#		Says why a stored copy can't be resurrected: there is none, it can't be
#		read back, or its type no longer exists or is retired (%RETIRED_NODETYPES).
#
#	Parameters
#		$node_id - the node_id of the stored copy
#		$burialground - optional, 'tomb' or 'heaven' (defaults to 'tomb')
#
#	Returns
#		The reason as a sentence, or undef if it can be resurrected
#
sub resurrect_refusal
{
	my ($this, $node_id, $burialground) = @_;
	$burialground = ($burialground // '') eq 'heaven' ? 'heaven' : 'tomb';

	my $copy = $this->sqlSelectHashref('type_nodetype, data', $burialground,
		'node_id=' . $this->quote($node_id));
	return "There is no copy of it in the $burialground." unless $copy;

	require Everything::Serialization;
	my $data = length($copy->{data} // '')
		? Everything::Serialization::safe_deserialize_dumper('my ' . $copy->{data}) : undef;
	return "Its stored copy can't be read back." unless ref($data) eq 'HASH';

	my $type_id = $copy->{type_nodetype};
	my $TYPE = ($type_id // '') =~ /\A\d+\z/ ? $this->getType($type_id) : undef;
	unless ($TYPE && $TYPE->{node_id}) {
		# A deleted nodetype may have its own copy in the tomb, which still has its name.
		my $name = ($type_id // '') =~ /\A\d+\z/
			? $this->sqlSelect('title', 'tomb', 'node_id=' . int($type_id)) : undef;
		return $name ? "Its type, $name, no longer exists." : "Its type no longer exists.";
	}
	return "Its type, $TYPE->{title}, is retired." if $RETIRED_NODETYPES{ $TYPE->{title} };

	return;
}


#############################################################################
#	Sub
#		resurrectNode
#
#	Purpose
#		Resurrect a deleted node from the tomb or heaven table.
#		This reverses the nukeNode operation by deserializing the node
#		data and reconstructing it in all appropriate tables.
#
#	Parameters
#		$node_id - the node_id to resurrect
#		$burialground - optional, 'tomb' or 'heaven' (defaults to 'tomb')
#
#	Returns
#		The resurrected node on success, undef on failure
#
sub resurrectNode
{
	my ($this, $node_id, $burialground) = @_;

	$burialground ||= 'tomb';

	# Check if node already exists - can't resurrect a living node
	my $existing = $this->getNodeById($node_id);
	return if $existing;

	# Nothing is written for a copy that can't come back (see resurrect_refusal).
	return if $this->resurrect_refusal($node_id, $burialground);

	my $tomb = $this->sqlSelectHashref('*', $burialground, 'node_id=' . $this->quote($node_id));
	my $nodeproto = Everything::Serialization::safe_deserialize_dumper('my ' . $tomb->{data});

	# Get the tables for this node type
	# Copy the array to avoid mutating the cached TYPE object
	my $typetables = [@{$this->getNodetypeTables($tomb->{type_nodetype}) || []}];

	push @$typetables, 'node';

	# Reconstruct the node in all tables
	foreach my $table (@$typetables)
	{
		my @fields = $this->getFieldsHash($table);
		my $insertref = {};

		foreach my $field_info (@fields)
		{
			my $field = $field_info->{Field};
			# Match original logic: try nodeproto first, then tomb, then 0
			# Use ||= to treat undef/0/"" as false and fall through
			$insertref->{$field} = $nodeproto->{$field};
			$insertref->{$field} ||= $tomb->{$field};
			$insertref->{$field} ||= 0;

			# Tomb/heaven dumps freeze a 1999-era schema snapshot, so a
			# resurrected node can carry a literal '0000-00-00 00:00:00' for a
			# date column (e.g. document.edittime, writeup.publishtime). That
			# string is truthy, so it survives the ||= chain above and would be
			# re-inserted verbatim — which MySQL 8.4 NO_ZERO_DATE rejects.
			# Coerce any zero-date on a date/datetime/timestamp column to the
			# birthday sentinel so un-nuke survives strict mode (#4074). This also
			# catches the numeric-0 fallback from the `||= 0` chain above, which
			# happens when a date column is absent from an older tomb dump: '0'
			# (and '', undef) are falsy and would otherwise be inserted verbatim,
			# which MySQL 8.4 NO_ZERO_DATE rejects just like '0000-00-00'.
			if (   ($field_info->{Type} || '') =~ /\b(?:date|datetime|timestamp)\b/i
				&& (!$insertref->{$field}
					|| $insertref->{$field} =~ /^0000-00-00/))
			{
				$insertref->{$field} = Everything::Constants::ZERO_DATE_SENTINEL;
			}
		}

		# Primary key may not be in the data if new tables added since nuke
		$insertref->{"${table}_id"} = $node_id;

		# Credentials never come back, even from an older copy that kept them. A resurrected
		# account has no usable password until it is reset; the salt lets a reset set one.
		foreach my $field (@{ $TOMB_NEVER_STORES{$table} || [] })
		{
			$insertref->{$field} = undef if exists $insertref->{$field};
		}
		if ($table eq 'user')
		{
			$insertref->{passwd} = Everything::Password::NO_PASSWORD();
			$insertref->{salt}   = Everything::Password::new_salt();
		}

		# Clean out any existing data and insert fresh
		$this->sqlDelete($table, "${table}_id=" . $this->quote($node_id));
		$this->sqlInsert($table, $insertref);
	}

	pop @$typetables; # Remove the "node" table we added
	my $type = $this->getType($tomb->{type_nodetype});
	Everything::Search->add_title($node_id, $tomb->{title}) if $type && Everything::Search->lists($type->{title});

	# Delete the tombstone now that resurrection is complete
	# This allows the node to be nuked again with a fresh tombstone if needed
	$this->sqlDelete($burialground, 'node_id=' . $this->quote($node_id));

	# Fetch and return the resurrected node (bypass cache since we just reconstructed it)
	my $resurrected = $this->getNodeById($node_id, 'nocache');

	return $resurrected;
}


#############################################################################
#	Sub
#		getType
#
#	Purpose
#		Get a nodetype.  This must be called to get a nodetype.  You
#		cannot retrieve a nodetype through selectNodeWhere, getNodeById,
#		etc.  Nodetypes are derived and inherit values from "parent"
#		nodetypes.  This takes care of the tricky part of getting the
#		nodetypes loaded and properly derives their values.
#
#	Returns
#		A hash ref to a nodetype node.  undef if not found
#
sub getType
{
	my ($this, $idOrName) = @_;
	my $TYPE;
	my $NODE;
	my $field;
	my $fromCache = 1;

	# We assume that the nodetypes join on the 'nodetype' table and the
	# nodetype 'nodetype' is always id #1.  If this changes, this will
	# break and we will need to change this stuff.

	# If they pass in a node, just take the id.
	$idOrName = $this->getId($idOrName) if ref $idOrName;

	return if((not defined $idOrName) || ($idOrName eq ''));

	if($idOrName =~ /\D/) # Does it contain non-digits?
	{
		# It is a string name of the nodetype we are looking for.
		$TYPE = $this->{cache}->getCachedNodeByName($idOrName, 'nodetype');

		if(not defined $TYPE)
		{
			$TYPE = $this->sqlSelectHashref('*',
				'node left join nodetype on node_id=nodetype_id',
				'title=' . $this->quote($idOrName) . ' && type_nodetype=1');

			$fromCache = 0;
		}
	}
	elsif($idOrName > 0)
	{
		# Its an id
		$TYPE = $this->{cache}->getCachedNodeById($idOrName);

		if(not defined $TYPE)
		{
			$TYPE = $this->sqlSelectHashref('*',
				'node left join nodetype on node_id=nodetype_id',
				"node_id=$idOrName && type_nodetype=1");
			
			$fromCache = 0;
		}
	}
	else
	{
		# We only get here if the id is zero or negative
		return;
	}

	# If we did not find a matching nodetype, forget it.
	return unless(defined $TYPE);

	if(not exists $$TYPE{type})
	{
		# We need to assign the "type".
		if($$TYPE{node_id} == 1) {
			# This is the nodetype nodetype, it is its own type.
			$$TYPE{type} = $TYPE;
		}
		else
		{
			# Get the type and assign it.
			$$TYPE{type} = $this->getType($$TYPE{type_nodetype});
		}
	}
	
	if(not exists $$TYPE{resolvedInheritance})
	{
		$TYPE = $this->deriveType($TYPE);
		# If this didn't come from the cache, we need to cache it
		$this->{cache}->cacheNode($TYPE, 1) if((not $fromCache) && 
			(not $this->{staticNodetypes}));
		
		# If we have static nodetypes, we can do a performance enhancement
		# by caching the completed nodes.
		$this->{cache}->cacheNode($TYPE, 1) if($this->{staticNodetypes});
	}
	
	return $TYPE;
}


#############################################################################
#	Sub
#		getAllTypes
#
#	Purpose
#		This returns an array that contains all of the nodetypes in the
#		system.  Useful for knowing what nodetypes exist.
#
#	Parameters
#		None
#
#	Returns
#		An array of TYPE hashes of all the nodetypes in the system
#
sub getAllTypes
{
	my ($this) = @_;
	my $sql;
	my $cursor;
	my @allTypes = ();
	my $node_id;
	my $TYPE = $this->getType('nodetype');

	$sql = 'SELECT node_id FROM node WHERE type_nodetype = ' . $$TYPE{node_id};
	$cursor = $this->{dbh}->prepare($sql);
	if($cursor && $cursor->execute())
	{
		while( ($node_id) = $cursor->fetchrow() )
		{
			$TYPE = $this->getType($node_id);
			push @allTypes, $TYPE;
		}
		
		$cursor->finish();
	}

	return @allTypes;
}


#############################################################################
#   Sub
#       getFields
#
#   Purpose
#       Get the field names of a table.
#
#   Parameters
#       $table - the name of the table of which to get the field names
#
#   Returns
#       An array of field names
#
sub getFields
{
	my ($this, $table) = @_;

	return $this->getFieldsHash($table, 0);
}


#############################################################################
#   Sub
#       getFieldsHash
#
#   Purpose
#       Given a table name, returns a list of the fields or a hash.
#
#   Parameters
#       $table - the name of the table to get fields for
#       $getHash - set to 1 if you would also like the entire field hash
#           instead of just the field name. (set to 1 by default)
#
#   Returns
#       Array of field names, if getHash is 1, it will be an array of
#       hashrefs of the fields.
#
sub getFieldsHash
{
	my ($this, $table, $getHash) = @_;
	my $field;
	my @fields;
	my $value;

	$getHash = 1 if(not defined $getHash);
	$table ||= 'node';

	if (ref $table eq 'ARRAY') {

			my $paramList = ' (?' . (', ?' x (-1 + scalar @$table)) . ') ';
			my $sqlQuery = qq|
SELECT TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, DATA_TYPE
	FROM INFORMATION_SCHEMA.COLUMNS
	WHERE TABLE_NAME IN
		$paramList
		AND table_schema = ?|;

			return $this->{dbh}->selectall_hashref(
			  $sqlQuery
			  , [ 'TABLE_NAME', 'ORDINAL_POSITION' ]
			  , {}, (@$table, $this->{dbname})
			  );

	} else {

			my $cursor = $this->{dbh}->prepare_cached("SHOW COLUMNS FROM $table");

			$cursor->execute;
			while ($field = $cursor->fetchrow_hashref)
			{
				$value = ( ($getHash == 1) ? $field : $$field{Field});
				push @fields, $value;
			}

			$cursor->finish();

			return @fields;

	}
}


#############################################################################
#	Sub
#		tableExists
#
#	Purpose
#		Check to see if a table of the given name exists in this database.
#
#	Parameters
#		$tableName - the table to check for.
#
#	Returns
#		1 if it exists, 0 if not.
#
sub tableExists
{
	my ($this, $tableName) = @_;
	my $cursor = $this->{dbh}->prepare('SHOW TABLES');
	my $table;
	my $exists = 0;

	$cursor->execute();
	while((($table) = $cursor->fetchrow()) && (not $exists))
	{
		  $exists = 1 if($table eq $tableName);
	}

	$cursor->finish();

	return $exists;
}


#############################################################################
#	Sub
#		createNodeTable
#
#	Purpose
#		Create a new database table for a node, if it does not already
#		exist.  This creates a new table with one field for the id of
#		the node in the form of tablename_id.
#
#	Parameters
#		$tableName - the name of the table to create
#
#	Returns
#		1 if successful, 0 if failure, -1 if it already exists.
#
# A table or column name the DDL helpers will put into SQL: letters, digits and _, starting
# with a letter or _ (MySQL's unquoted identifier rules, 64 characters at most).
sub is_sql_identifier
{
	my ($this, $name) = @_;
	return (defined $name && !ref $name && $name =~ /\A[A-Za-z_][A-Za-z0-9_]{0,63}\z/) ? 1 : 0;
}

sub createNodeTable
{
	my ($this, $table) = @_;
	return 0 unless $this->is_sql_identifier($table);
	my $tableid = $table . '_id';
	my $result;

	return -1 if($this->tableExists($table));

	$result = $this->executeQuery("CREATE TABLE $table ($tableid int(11)" .
		" DEFAULT '0' NOT NULL, PRIMARY KEY($tableid))");

	return $result;
}


#############################################################################
#	Sub
#		dropNodeTable
#
#	Purpose
#		Drop (delete) a table from a the database.  Note!!! This is
#		perminent!  You will lose all data in that table.
#
#	Parameters
#		$table - the name of the table to drop.
#
#	Returns
#		1 if successful, 0 otherwise.
#
sub dropNodeTable
{
	my ($this, $table) = @_;
	return 0 unless $this->is_sql_identifier($table);
	
	# These are the tables that we don't want to drop.  Dropping one
	# of these, could cause the entire system to break.  If you really
	# want to drop one of these, do it from the command line.
	my @nodrop = (
		'container',
		'document',
		'htmlcode',
		'image',
		'links',
		'maintenance',
		'node',
		'nodegroup',
		'nodelet',
		'nodetype',
		'note',
		'rating',
		'user',
		'useractionlog' );

	foreach (@nodrop)
	{
		if($_ eq $table)
		{
			Everything::Log->to_file("WARNING! Attempted to drop core table $table!");
			return 0;
		}
	}
	
	return 0 unless($this->tableExists($table));

	Everything::Log->to_file("Dropping table $table");
	return $this->executeQuery("DROP TABLE $table");
}


#############################################################################
#	Sub
#		addFieldToTable
#
#	Purpose
#		Add a new field to an existing database table.
#
#	Parameters
#		$table - the table to add the new field to.
#		$fieldname - the name of the field to add
#		$type - the type of the field (ie int(11), char(32), etc)
#		$primary - (optional) is this field a primary key?  Defaults to no.
#		$default - (optional) the default value of the field.
#
#	Returns
#		1 if successful, 0 if failure.
#
sub addFieldToTable
{
	my ($this, $table, $fieldname, $type, $primary, $default) = @_;
	my $sql;

	return 0 if(($table eq '') || ($fieldname eq '') || ($type eq ''));
	return 0 unless $this->is_sql_identifier($table) && $this->is_sql_identifier($fieldname);
	return 0 unless $type =~ /\A[A-Za-z]+(?:\(\d+(?:,\d+)?\))?(?: unsigned)?\z/;

    if(not defined $default)
	{
		if($type =~ /^int/i)
		{
			$default = 0;
		}
		else
		{
			$default = '';
		}
	}
	elsif($type =~ /^text/i)
	{
		# Text blobs cannot have default strings.  They need to be empty.
		$default = '';
	}
	
	$sql = "ALTER TABLE $table ADD $fieldname $type";
	$sql .= " DEFAULT " . $this->quote($default) . " NOT NULL";

	$this->executeQuery($sql);

	if($primary)
	{
		# This requires a little bit of work.  We need to figure out what
		# primary keys already exist, drop them, and then add them all
		# back in with the new key.
		my @fields = $this->getFieldsHash($table);
		my @prikeys;
		my $primaries;

		foreach my $field (@fields)
		{
			push @prikeys, $$field{Field} if($$field{Key} eq 'PRI');
		}

		$this->executeQuery("ALTER TABLE $table DROP PRIMARY KEY") if(@prikeys > 0);

		push @prikeys, $fieldname; # add the new field to the primaries
		$primaries = join ',', @prikeys;
		$this->executeQuery("ALTER TABLE $table ADD PRIMARY KEY($primaries)");
	}

	return 1;
}


#############################################################################
#	Sub
#		dropFieldFromTable
#
#	Purpose
#		Remove a field from the given table.
#
#	Parameters
#		$table - the table to remove the field from
#		$field - the field to drop
#
#	Returns
#		1 if successful, 0 if failure
#
sub dropFieldFromTable
{
	my ($this, $table, $field) = @_;
	my $sql;

	return 0 unless $this->is_sql_identifier($table) && $this->is_sql_identifier($field);
	$sql = "ALTER TABLE $table DROP $field";

	return $this->executeQuery($sql);
}


#############################################################################
#	Sub
#		quote
#
#	Purpose
#		A quick access to DBI's quote function for quoting strings so that
#		they do not affect the sql queries.
#
#	Paramters
#		$str - the string to quote
#
#	Returns
#		The quoted string
#
sub quote
{
	my ($this, $str) = @_;

	return ($this->{dbh}->quote($str));
}


#############################################################################
#	Sub
#		genWhereString
#
#	Purpose
#		This code was stripped from selectNodeWhere.  This takes a WHERE
#		hash and a string for ordering and generates the appropriate where
#		string to pass along with a select-type sql command.  The code is
#		in this function so we can re-use it.
#
#	Notes
# 		You will note that this is not a full-featured WHERE generator --
# 		there is no way to do "field1=foo OR field2=bar" 
# 		you can only OR on the same field and AND on different fields
# 		I haven't had to worry about it yet.  That day may come
#
#	Parameters
#		WHERE - a reference to a hash that contains the criteria (ie
#			title => 'the node', etc).
#		TYPE - a hash reference to the nodetype
#		orderby - a string that contains information on how the sql
#			query should order the result if more than one match is found.
#
#	Returns
#		A string that can be used for the sql query.
#
sub genWhereString
{
	my ($this, $WHERE, $TYPE, $orderby) = @_;
	my $wherestr = '';
	my $tempstr;

	if (UNIVERSAL::isa($WHERE,'HASH')) {
	foreach my $key (keys %$WHERE)
	{
		$tempstr = '';

		# if your where hash includes a hash to a node, you probably really
		# want to compare the ID of the node, not the hash reference.
		if (Scalar::Util::blessed($$WHERE{$key}) || UNIVERSAL::isa($$WHERE{$key}, 'HASH'))
		{
			$$WHERE{$key} = $this->getId($$WHERE{$key});
		}

		# If $key starts with a '-', it means its a single value.
		if ($key =~ /^(\-?)LIKE\-/)
		{
			my $value = $$WHERE{$key};

			if ($1 ne '-') {
				$value = $this->quote($value);
			}

			$key =~ s/^\-?LIKE\-//;
			$tempstr .= "$key LIKE $value";
		}
		elsif ($key =~ /^\-/)
		{
			$key =~ s/^\-//;
			$tempstr .= $key . '=' . $$WHERE{'-' . $key};
		}
		else
		{
			#if we have a list, we join each item with ORs
			if (ref ($$WHERE{$key}) eq 'ARRAY')
			{
				my $LIST = $$WHERE{$key};
				my $orstr = '';

				foreach my $item (@$LIST)
				{
					$orstr .= ' or ' if($orstr ne '');
					$item = $this->getId($item);
					$orstr .= $key . '=' . $this->quote($item);
				}

				$tempstr .= '(' . $orstr . ')';
			}
			elsif($$WHERE{$key})
			{
				$tempstr .= $key . '=' . $this->quote($$WHERE{$key});
			}
		}

		if($tempstr ne '')
		{
			#different elements are joined together with ANDS
			$wherestr .= " && \n" if($wherestr ne '');
			$wherestr .= $tempstr;
		}
	}
	} else { $wherestr .= $WHERE; }

	if(defined $TYPE)
	{
		$wherestr .= ' &&' if($wherestr ne '');
		$wherestr .= " type_nodetype=$$TYPE{node_id}";
	}

	$wherestr .= " ORDER BY $orderby" if $orderby;
	
	return $wherestr;
}


#############################################################################
#	"Private" functions to this module
#############################################################################


#############################################################################
sub deriveType
{
	my ($this, $TYPE) = @_;
	my $PARENT;
	my $NODETYPE;
	
	# If this type has been derived already, don't do it again.
	return $TYPE if(exists $$TYPE{resolvedInheritance});

	# Make a copy of the TYPE.  We don't want to change whatever is stored
	# in the cache if static nodetypes are turned off.
	foreach my $field (keys %$TYPE)
	{
		$$NODETYPE{$field} = $$TYPE{$field};
	}

	$$NODETYPE{sqltablelist} = $$NODETYPE{sqltable};
	if(not defined $$NODETYPE{sqltablelist})
	{
		# We'll want a cleaner way of doing this, for now this suppresses errors on bootstrap
		$$NODETYPE{sqltablelist} = '';
	}

	# A blank grouptable means "inherit the parent's", whether it's stored as '' or NULL.
	# (Prod stores ''; a NULL skipped the inheritance below, so collaborations, which extend
	# usergroup, lost their members.) (#4631)
	$$NODETYPE{grouptable} = '' if not defined $$NODETYPE{grouptable};

	$PARENT = $this->getType($$NODETYPE{extends_nodetype});

	if(defined $PARENT)
	{
		foreach my $field (keys %$PARENT)
		{
			# We add some fields that are not apart of the actual
			# node, skip these because they are never inherited
			# anyway. (if more custom fields are added, add them
			# here.  We don't want to inherit them.)
			my %skipfields = (
				'tableArray' => 1,
				'resolvedInheritance' => 1 );

			next if(exists $skipfields{$field});
			next if(not defined $$NODETYPE{$field});
			# If a field in a nodetype is '-1', this field is derived from
			# its parent.
			if($$NODETYPE{$field} eq '-1')
			{
				$$NODETYPE{$field} = $$PARENT{$field};
			}
			elsif(($field eq 'sqltablelist') && defined($$PARENT{$field}))
			{
				# Inherited sqltables are added onto the list.  Derived
				# nodetypes "extend" parent nodetypes.
				$$NODETYPE{$field} .= ',' if($$NODETYPE{$field} ne '');
				$$NODETYPE{$field} .= "$$PARENT{$field}";
			}
			elsif(($field eq 'grouptable') && defined($$PARENT{$field}) &&
				($$NODETYPE{$field} eq ''))
			{
				# We are inheriting from a group nodetype and we have not
				# specified a grouptable, so we will use the same table
				# as our parent nodetype.
				$$NODETYPE{$field} = $$PARENT{$field};
			}
		}
	}

	$this->getNodetypeTables($NODETYPE);

	# If this is the 'nodetype' nodetype, we need to reassign the 'type'
	# field to point to this completed nodetype.
	if($$NODETYPE{title} eq 'nodetype')
	{
		$$NODETYPE{type} = $NODETYPE;
	}
	
	# Flag this nodetype as complete.  We use this for checking to make
	# sure that it is a valid nodetype.  This should be the only place
	# that this flag gets set!
	$$NODETYPE{resolvedInheritance} = 1;

	return $NODETYPE;
}


#############################################################################
#	Sub
#		getNodetypeTables
#
#	Purpose
#		Returns an array of all the tables that a given nodetype joins on.
#		This will create the array, if it has not already created it.
#
#	Parameters
#		typeNameOrId - The string name or integer Id of the nodetype
#
#	Returns
#		A reference to an array that contains the names of the tables
#		to join on.  If the nodetype does not join on any tables, the
#		array is empty.
#
sub getNodetypeTables
{
	my ($this, $TYPE) = @_;
	$TYPE = $this->getType($TYPE) unless ref $TYPE;
	my $tables;
	my @tablelist;
	my @nodupes;
	my $warn = '';

	if(defined $$TYPE{tableArray})
	{
		# We already calculated this, return it.
		return $$TYPE{tableArray};
	}

	$tables = $$TYPE{sqltablelist};

	if((defined $tables) && ($tables ne ''))
	{
		my %tablehash;

		# remove all spaces (table names should not have spaces in them)
		$tables =~ s/ //g;

		# Remove any crap that the user may put in there (stray commas, etc).
		$tables =~ s/,{2,}/,/g;
		$tables =~ s/^,//;
		$tables =~ s/,$//;

		@tablelist = split ',', $tables;

		# Make sure there are no dupes!
		foreach (@tablelist)
		{
			if(defined $tablehash{$_})
			{
				$tablehash{$_} = $tablehash{$_} + 1;
			}
			else
			{
				$tablehash{$_} = 1;
			}
		}

		foreach (keys %tablehash)
		{
			$warn .= "table '$_' : $tablehash{$_}\n" if($tablehash{$_} > 1);
			push @nodupes, $_;
		}

		if($warn ne '')
		{
			$warn = 'WARNING: Duplicate tables for nodetype ' .
				$$TYPE{title} . ":\n" . $warn;

			Everything::Log->to_file($warn);
		}

		# Store the table array in case we need it again.
		$$TYPE{tableArray} = \@nodupes;
	}
	else
	{
		my @emptyArray;
		
		# Just an empty array.
		$$TYPE{tableArray} = \@emptyArray;
	}

	return $$TYPE{tableArray};
}

#############################################################################
#	Sub
#		nodeMaintenance
#
#	Purpose
#		E2nodes, writeups, drafts and node forwards need some extra work on
#		every save or delete, whoever does it: Everything::Delegation::maintenance.
#
#	Parameters
#		$node_id -  a node hash or id that is being affected
#		$op - the operation being performed (typically, 'create', 'update',
#			or 'delete')
#
#	Returns
#		0 if error.  1 otherwiwse.
#
sub nodeMaintenance
{
	my ($this, $node_id, $op) = @_;

	my $thisnode = $node_id;
        $this->getRef($thisnode);
        return unless $thisnode;
        my $maintenance_name = $thisnode->{type}->{title}.'_'.$op;
        if(my $delegation = Everything::Delegation::maintenance->can($maintenance_name))
        {
		return $delegation->($this, $Everything::HTML::USER, $Everything::APP, $node_id);
	}else{
		return;
	}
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
	my ($this, $arg) = @_;

	# A node object isn't a hash: ask it for its id. Plain hashrefs keep the historical behaviour.
	#
	# Deliberately isa('Everything::Node'), not can('node_id'): every node class roots at
	# Everything::Node, whereas can() would also capture unrelated objects that happen to expose a
	# node_id method. Anything else falls through to the hashref branch exactly as before,
	# including blessed non-node hashrefs that carry a {node_id} key.
	if (Scalar::Util::blessed($arg) && $arg->isa('Everything::Node')) { return $arg->node_id; }

	if (UNIVERSAL::isa($arg, 'HASH')) {$arg = $$arg{node_id};}
	return $arg;
}


#############################################################################
#	Sub
#		getRef
#
#	Purpose
#		This makes sure that we have an array of node hashes, not node id's.
#
#	Parameters
#		Any number of node id's or node hashes (ie getRef( $n[0], $n[1], ...))
#
#	Returns
#		The node hash of the first element passed in.
#
sub getRef
{
	my $this = shift @_;
	
	for (my $i = 0; $i < @_; $i++)
	{ 
		unless (ref ($_[$i]))
		{
			$_[$i] = $this->getNodeById($_[$i]) if($_[$i]);
		}
	}
	
	return ref $_[0];
}


#############################################################################
#	Sub
#		isNodetype
#
#	Purpose
#		Checks to see if the given node is nodetype or not.
#
#	Parameters
#		$NODE - the node to check
#
#	Returns
#		true if the node is a nodetype, false otherwise.
#
sub isNodetype
{
	my ($this, $NODE) = @_;
	$this->getRef($NODE);

	return 0 if (not ref $NODE);

	# If this node's type is a nodetype, its a nodetype.
	my $TYPE = $this->getType('nodetype');
	return ($$NODE{type_nodetype} == $$TYPE{node_id});
}


#############################################################################
#	Sub
#		isGroup
#
#	Purpose
#		Check to see if a nodetpye is a group.  Groups have a value
#		in the grouptable field.
#
#	Parameters
#		$NODETYPE - the node hash or hashreference to a nodetype node.
#
#	Returns
#		The name of the grouptable if the nodetype is a group, 0 (false)
#		otherwise.
#
sub isGroup
{
	my ($this, $NODETYPE) = @_;
	my $groupTable;
	$this->getRef($NODETYPE);
	
	$groupTable = $$NODETYPE{grouptable};

	return $groupTable if($groupTable);

	return 0;
}


#############################################################################
# A node object's row; anything else as it is
sub _row
{
	my ($N) = @_;
	return Scalar::Util::blessed($N) && $N->isa('Everything::Node') ? $N->NODEDATA : $N;
}

#############################################################################
sub canCreateNode {
	#returns true if nothing is set
	my ($this, $USER, $TYPE) = @_;
	$this->getRef($TYPE);

	return 1 unless $$TYPE{writers_user};
	return $this->isApproved ($USER, $$TYPE{writers_user});
}


#############################################################################
sub canDeleteNode {
	#returns false if nothing is set (except for SU)
	my ($this, $USER, $NODE) = @_;
	$NODE = _row($NODE);
	$this->getRef($NODE);

	return 0 if((not defined $NODE) || ($NODE == 0));
	return $this->isApproved($USER, $$NODE{type}{deleters_user});
}


#############################################################################
sub canUpdateNode {
	my ($this, $USER, $NODE) = @_;
	$NODE = _row($NODE);
	$this->getRef($NODE);
	return 0 if((not defined $NODE) || ($NODE == 0));
	$EDS ||= $this->getNode('Content Editors', 'usergroup');
	my $type = $$NODE{type}{title} // '';
	# Check if user is in content editors (using isApproved to handle nested groups)
	if ($type && grep {$_ eq $type}('writeup','document','oppressor_document','category')) {
		return 1 if $this->isApproved($USER, $EDS);
	}
	return $this->isApproved ($USER, $$NODE{author_user});
}


#############################################################################
sub canReadNode { 
	#returns true if nothing is set
	my ($this, $USER, $NODE) = @_;

	$NODE = _row($NODE);
	$this->getRef($NODE);

	return 0 if((not defined $NODE) || ($NODE == 0));
	# Not a node (e.g. the -1 superuser placeholder getRef leaves as it is): nothing to read. #4753
	return 0 unless UNIVERSAL::isa($NODE, 'HASH');
	return 1 unless $$NODE{type}{readers_user};
	return $this->isApproved($USER, $$NODE{type}{readers_user});
}


#############################################################################
#	Sub
#		isApproved
#
#	Purpose
#		Checks to see if the given user is approved within a given group 
#
#	Parameters
#		$user - reference to a user node hash  (-1 if super user)
#		$NODE - reference to a nodegroup that the user might be in 
#
#	Returns
#		true if the user is authorized, false otherwise
#
sub isApproved
{
	my ($this, $USER, $NODE, $NOGODS) = @_;

	return 0 if(not defined $USER);
	return 0 if(not defined $NODE);

	return 1 if(not defined($NOGODS) and $this->isGod($USER));

	my $user_id = $this->getId($USER);
	return 0 unless defined $user_id;
	my $node_id = $this->getId($NODE);
	return 0 unless defined $node_id;
	return 0 unless $node_id;  # Also reject node_id of 0
	return 1 if ($user_id == $node_id);

	#you're always approved if it's yourself...

	$this->getRef($NODE);

	# Ensure the node was properly resolved with a valid type
	return 0 unless ref($$NODE{type}) eq 'HASH';

	# Only cache and check group membership for actual group nodes.
	# Non-group nodes (like users) have no members besides themselves,
	# and caching them pollutes the groupCache with user nodes.
	return 0 unless $this->isGroup($$NODE{type});

	# If we short circuit out the flattening, it's a performance gain
	$this->groupCache($NODE, $this->selectNodegroupFlat($NODE)) unless $this->hasGroupCache($NODE);
	return $this->existsInGroupCache($NODE, $user_id);
}


#############################################################################
#	Sub
#		isGod
#
#	Purpose
#		Checks to see if a user is in the gods group.  This includes root
#		and '-1' as gods.  This also checks sub groups so you can have
#		other usergroups in the gods group.
#
#	Parameters
#		$USER - an id or HASH ref to a user node.
#
#	Returns
#		1 if the user is a god, 0 otherwise
#
sub isGod
{
	my ($this, $USER) = @_;
	my $user_id;
	my $usergroup;
	my $GODS;

	return 1 if($USER == -1);

	$this->getRef($USER);

	$user_id = $this->getId($USER);
	$usergroup = $this->getType('usergroup');

	($GODS) = $this->getNode('gods', $usergroup);

	$this->groupCache($GODS, $$GODS{group}, 'plain') unless $this->hasGroupCache($GODS);
	return $this->existsInGroupCache($GODS, $user_id);
}


#############################################################################
#	Sub
#		selectNodegroupFlat
#
#	Purpose
#		This recurses through the nodes and node groups that this group
#		contains getting the node hash for each one on the way.
#
#	Parameters
#		$NODE - the group node to get node hashes for.
#
#	Returns
#		An array of node hashes that belong to this group.
#
sub selectNodegroupFlat
{
	my ($this, $NODE) = @_;

	return $this->flattenNodegroup($NODE);
}


#############################################################################
#	Sub
#		flattenNodegroup
#
#	Purpose
#		Returns an array of node hashes that all belong to the given
#		group.  If the given node is not a group, its just assumed that
#		a single node is in its own "group".
#
#	Parameters
#		$NODE - the node (preferably a group node) in which to get the
#			nodes that are within its group.
#
#	Returns
#		An array of node hashrefs of all of the nodes in this group.
#
sub flattenNodegroup
{
	my ($this, $NODE, $groupsTraversed) = @_;
	my @listref;
	my $group;

	return if (not defined $NODE);

	# If groupsTraversed is not defined, initialize it to an empty
	# hash reference.
	$groupsTraversed ||= {};  # anonymous empty hash

	$this->getRef($NODE);

	if ($this->isGroup($$NODE{type}))
	{
		# return if we have already been through this group.  Otherwise,
		# we will get stuck in infinite recursion.
		return if($$groupsTraversed{$$NODE{node_id}});
		$$groupsTraversed{$$NODE{node_id}} = $$NODE{node_id};

		foreach my $groupref (@{ $$NODE{group} })
		{
			$group = $this->flattenNodegroup($groupref, $groupsTraversed);
			push(@listref, @$group) if(defined $group);
		}

		return \@listref;
  	}
	else
	{ 
		return [$NODE];
	}
}


#############################################################################
#	Sub
#		insertIntoNodegroup
#
#	Purpose
#		This will insert a node(s) into a nodegroup.
#
#	Parameters
#		NODE - the group node to insert the nodes.
#		USER - the user trying to add to the group (used for authorization)
#		insert - the node or array of nodes to insert into the group
#		orderby - the criteria of which to order the nodes in the group
#
#	Returns
#		The group NODE hash that has been refreshed after the insert.
#		undef if the user does not have permissions to change this group.
#
sub insertIntoNodegroup
{
	my ($this, $NODE, $USER, $insert, $orderby) = @_;
	$this->getRef($NODE);
	my $insertref;
	my $TYPE;
	my $groupTable;
	my $nodegroup_rank;
	my $nodegroup_rank_column = $this->nodegroupRankColumn;

	return unless($this->canUpdateNode ($USER, $NODE));

	$TYPE = $NODE->{type};
	$groupTable = $this->isGroup($TYPE);

	# We need a nodetype, darn it!
	if(not defined $TYPE)
	{
		return 0;
	}
	elsif(not $groupTable)
	{
		return 0;
	}

	if(ref ($insert) eq 'ARRAY')
	{
		$insertref = $insert;

		# If we have an array, the order is specified by the order of
		# the elements in the array.
		undef $orderby;
	}
	else
	{
		#converts to a list reference w/ 1 element if we get a scalar
		$insertref = [$insert];
	}

	foreach my $INSERT (@{$insertref})
	{
		$this->getRef($INSERT);
		my $maxOrderBy;

		# This will return a value if the select is not empty.  If
		# it is empty (there is nothing in the group) it will be null.
		($maxOrderBy) = $this->sqlSelect('MAX(orderby)', $groupTable, $groupTable . "_id=$$NODE{node_id}");

		if (defined $maxOrderBy)
		{
			# The group is not empty.  We may need to change some ordering
			# information.
			if ((defined $orderby) && ($orderby <= $maxOrderBy))
			{
				# The caller of this function specified an order position
				# for the new node in the group.  We need to make a spot
				# for it.  To do this, we will increment each orderby
				# field that is the same or higher than the orderby given.
				# If orderby is greater than the current max orderby, we
				# don't need to do this.
				$this->sqlUpdate($groupTable, { '-orderby' => 'orderby+1' },
					$groupTable. "_id=$$NODE{node_id} && orderby>=$orderby");
			}
			elsif(not defined $orderby)
			{
				$orderby = $maxOrderBy+1;
			}
		}
		elsif(not defined $orderby)
		{
			$orderby = 0;  # start it off
		}

		# The next free rank. Another process adding to this group can take it first, and then the
		# insert is refused as a duplicate, so look again. Also after a deadlock, unless this is part
		# of a transaction: that's gone then, and whoever began it has to start again.
		for my $tries_left (reverse 0 .. 19)
		{
			local $this->{dbh}->{PrintError} = 0;
			last if eval {
				$nodegroup_rank = $this->sqlSelect("MAX($nodegroup_rank_column)", $groupTable, $groupTable . "_id=$$NODE{node_id}", 'FOR UPDATE');

				# If rank exists, increment it.  Otherwise, start it off at zero.
				$nodegroup_rank = ((defined $nodegroup_rank) ? $nodegroup_rank+1 : 0);

				$this->sqlInsert($groupTable, { $groupTable . '_id' => $$NODE{node_id},
					$nodegroup_rank_column => $nodegroup_rank, node_id => $$INSERT{node_id},
					orderby => $orderby});
			};
			my ($error, $number) = ($this->{dbh}->errstr // $@, $this->{dbh}->err // 0);
			next if $tries_left && $number == 1062;    # duplicate key
			next if $tries_left && $number == 1213 && $this->{dbh}->{AutoCommit};    # deadlock
			die "$error\n" if $this->{dbh}->{RaiseError};
			Everything::printErr("insertIntoNodegroup: node $$INSERT{node_id} isn't in group $$NODE{node_id}: $error");
			last;
		}

		# if we have more than one, we need to clear this so the other
		# inserts work.
		undef $orderby;
	}

	#we should also refresh the group list ref stuff
	$this->{cache}->incrementGlobalVersion($NODE);
	$_[1] = $this->getNodeById($NODE, 'force'); #refresh the group
	return $_[1];
}


#############################################################################
#	Sub
#		removeFromNodegroup
#
#	Purpose
#		Remove a node from a group.
#
#	Parameters
#		$GROUP - the group in which to remove the node from
#		$NODE - the node to remove
#		$USER - the user who is trying to do this (used for authorization)
#
#	Returns
#		The newly refreshed nodegroup hash.  If you had called
#		selectNodegroupFlat on this before, you will need to do it again
#		as all data will have been blown away by the forced refresh.
#
sub removeFromNodegroup 
{
	my ($this, $GROUP, $NODE, $USER) = @_;
	$this->getRef($GROUP);
	my $groupTable;
	my $success;
	
	($groupTable = $this->isGroup($$GROUP{type})) or return; 
	$this->canUpdateNode($USER, $GROUP) or return; 

	my $node_id = $this->getId($NODE);

	$success = $this->sqlDelete ($groupTable,
		$groupTable . "_id=$$GROUP{node_id} && node_id=$node_id");

	if($success)
	{
		# The group changed, not the node: bump the group so every worker reloads it.
		$this->{cache}->incrementGlobalVersion($GROUP);
		# If the delete did something, we need to refresh this group node.	
		$_[1] = $this->getNodeById($GROUP, 'force'); #refresh the group
	}

	return $_[1];
}


#############################################################################
#	Sub
#		replaceNodegroup
#
#	Purpose
#		This removes all nodes from the group and inserts new nodes, or
#		changes nothing if one of them can't be written.
#
#	Parameters
#		$GROUP - the group to clean out and insert new nodes
#		$REPLACE - A node or array of nodes to be inserted
#		$USER - the user trying to do this (used for authorization).
#
#	Returns
#		The group NODE hash that has been refreshed after the insert, or
#		undef if nothing was changed
#
sub replaceNodegroup
{
	my ($this, $GROUP, $REPLACE, $USER) = @_;
	$this->getRef($GROUP);
	my $groupTable;

	$this->canUpdateNode($USER, $GROUP) or return; 
	($groupTable = $this->isGroup($$GROUP{type})) or return; 
	
	my $replace = sub {
		$this->sqlDelete ($groupTable, $groupTable . "_id=$$GROUP{node_id}");
		return $this->insertIntoNodegroup ($GROUP, $USER, $REPLACE);
	};

	# In a transaction that's already begun, it's part of that one
	return $_[1] = $replace->() unless $this->{dbh}->{AutoCommit};

	my $error;
	my $done = $this->transactionWrap(sub { eval { $replace->(); 1 } or do { $error = $@; die $error } });
	Everything::printErr("replaceNodegroup: group $$GROUP{node_id} is as it was: $error") unless $done;

	# Another worker can have read the old rows with the new version, before this was all saved
	$this->{cache}->incrementGlobalVersion($GROUP);
	$_[1] = $this->getNodeById($$GROUP{node_id}, 'force');
	return $done ? $_[1] : undef;
}


sub createMysqlProcedure
{
	my ($this, $procname, $parameters, $procbody, $type, $testonly) = @_;

	$parameters = '' unless defined($parameters);

	return unless defined($procname) and defined($procbody);
	return unless $procname =~ /\S/ and $procbody =~ /\S/;

	$type = 'PROCEDURE' unless(defined $type and $type ne '');
	$procbody =~ s/\r\n/\n/smg;
	if(!$testonly)
	{
		my $testresult = $this->createMysqlProcedure("ecore_test_$procname", $parameters, $procbody, $type, 1);
		if(ref $testresult ne 'ARRAY' or $testresult->[0] == 0)
		{
			return [0,$this->{dbh}->errstr];
		}else{
			$this->dropMysqlProcedure("ecore_test_$procname", $type);
		}
	}

	$this->{dbh}->{'AutoCommit'} = 0;
	local $this->{dbh}->{'RaiseError'} = 1;
	$this->dropMysqlProcedure($procname, $type);

	my $create_procedure = '';
	$create_procedure .= "CREATE $type $procname($parameters)\n";
	$create_procedure .= "BEGIN\n";
	$create_procedure .= "$procbody\n";
	$create_procedure .= "END\n";


	my $return_value = [1,''];
	try {
		eval {
			$this->{dbh}->do($create_procedure);
			$this->{dbh}->commit();
		} or do {
			$return_value = [0, $@];
		}
	} catch {
		$return_value = [0, $_];
	};

	$this->{dbh}->{'AutoCommit'} = 1;

	return $return_value;
}

sub dropMysqlProcedure
{
	my ($this, $procname, $type) = @_;

	return unless defined($procname) and $procname =~ /\S/;
	$type = 'PROCEDURE' unless(defined $type and $type ne '');

	return $this->{dbh}->do("DROP $type IF EXISTS $procname");
}

sub getNodeParam
{
	my ($this, $NODE, $paramname) = @_;
	return unless defined($NODE);
	return unless defined($paramname);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $NODE eq '')
	{
		$node_id = $NODE;
	}else{
		$node_id = $NODE->{node_id};
	}

	return unless $node_id;

	my $result = $this->{cache}->getCachedNodeParam($node_id, $paramname);

	return $result if defined $result;
	my ($paramvalue) = $this->sqlSelect('paramvalue','nodeparam','node_id='.$this->quote($node_id).' and paramkey='.$this->quote($paramname));
	$this->{cache}->setCachedNodeParam($node_id, $paramname, $paramvalue);

	return $paramvalue;
}

sub getNodeParams
{
	my ($this, $NODE) = @_;
	return unless defined($NODE);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $NODE eq '')
	{
		$node_id = $NODE;
	}else{
		$node_id = $NODE->{node_id};
	}

	return unless $node_id;

	my $params;
	my $csr = $this->sqlSelectMany('*','nodeparam','node_id='.$this->quote($node_id));
	while(my $row = $csr->fetchrow_hashref())
	{
		$params->{$row->{paramkey}} = $row->{paramvalue};
		$this->{cache}->setCachedNodeParam($node_id, $row->{paramkey}, $row->{paramvalue});
	}

	return $params;
}

sub setNodeParam
{
	my ($this, $NODE, $paramname, $paramvalue) = @_;
	return unless defined($NODE);
	return unless defined($paramname);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $NODE eq '')
	{
		$node_id = $NODE;
	}else{
		$node_id = $NODE->{node_id};
	}

	return unless $node_id;
	$this->executeQuery('INSERT into nodeparam VALUES('.join(',',$this->quote($node_id),$this->quote($paramname),$this->quote($paramvalue)).') ON DUPLICATE KEY UPDATE paramvalue='.$this->quote($paramvalue));
	return $this->{cache}->setCachedNodeParam($node_id, $paramname, $paramvalue);
}

sub getNodesWithParam
{
	my ($this, $paramname, $paramvalue) = @_;
	return unless defined($paramname);

	my $select_param_value = '';
	if(defined $paramvalue)
	{
		$select_param_value = ' and paramvalue='.$this->quote($paramvalue);
	}

	my $csr = $this->sqlSelectMany('node_id','nodeparam','paramkey='.$this->quote($paramname).$select_param_value);
	my $output;
	while(my $row = $csr->fetchrow_arrayref())
	{
		push @$output, $row->[0];
	}
	return $output;
}

sub deleteNodeParam
{
	my ($this, $NODE, $paramname) = @_;
	return unless defined($NODE);
	return unless defined($paramname);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $NODE eq '')
	{
		$node_id = $NODE;
	}else{
		$node_id = $NODE->{node_id};
	}

	return unless $node_id;

	$this->sqlDelete('nodeparam','node_id='.$this->quote($node_id).' and paramkey='.$this->quote($paramname));
	return $this->{cache}->deleteCachedNodeParam($node_id,$paramname);
}

sub stashData
{
  my ($this, $stash_name, $stash_values) = @_;

  # Low-level datastash primitive: fetch the node and encode/decode its JSON
  # every call. For request-path READS prefer cached_stash() below, which holds
  # the decoded structure in a per-worker TTL cache (the standing "permanent
  # cache" TODO). This raw read stays for the cron/write path, which wants the
  # live value to decide regeneration.
  my $stashnode = $this->getNode($stash_name, 'datastash');
  return unless $stashnode;

  my $json = JSON->new;
  if(defined($stash_values))
  {
    # write operation
    my $stash_text = $json->encode($stash_values);
    $stashnode->{vars} = $stash_text;
    $this->updateNode($stashnode, -1);
    # Invalidate this worker's decode cache so a same-worker read sees the write
    # immediately; other workers re-sync via the last_update delta (cached_stash).
    delete $this->{_stash_cache}{$stash_name};
    return $stash_values;
  }else{
    # read operation. Guard an empty/missing/malformed vars column: a bare decode
    # of undef or '' dies with "malformed JSON" and 500s the page (e.g. a stash the
    # cron never populated, or -- pre-#4444 -- a nodetype-construction bug that
    # dropped the vars column). A stash with no usable data reads as undef, the same
    # contract as the missing-node case above. (#4446)
    my $raw = $stashnode->{vars};
    return unless (defined $raw && length $raw);
    my $decoded = eval { $json->decode($raw) };
    if($@)
    {
      Everything::Log->to_file("stashData: malformed JSON in datastash '$stash_name' -- treating as empty: $@");
      return;
    }
    return $decoded;
  }
}

# Per-worker TTL cache for datastash reads. stashData() re-decodes multi-KB JSON
# on every call; cached_stash() decodes a stash at most once per refresh WINDOW
# (and skips the node fetch entirely on a hit), reusing the DataStash framework's
# own freshness signals -- so this also drops the datastash version-validation
# query from per-request to per-window (#4385 datastash-TTL lever, #3981 dedup).
#
# Validity is gated on the cron's `last_update` nodeparam (the same stamp
# DataStash::stash_set_updated writes). An entry is served untouched until its
# next_check; on expiry we read last_update ONCE and only RE-DECODE when it has
# advanced (delta > 0). A quiet expiry (cron hasn't regenerated yet) keeps the
# existing decode and backs off STASH_CACHE_GRACE seconds. last_update is a single
# shared stamp, so every worker derives the same window -- no cross-worker state.
#
# Returns the cached decoded structure; treat it as READ-ONLY -- callers must
# build new structures from it (the front-page controllers `push @new, {...}`),
# not mutate it in place, or they corrupt it for the next caller on this worker.
my $STASH_CACHE_GRACE            = 30;   # re-check backoff while the cron is late. With the
                                         # self-tuning window (cached_stash) this fires only on
                                         # the first cycle + genuine cron lateness, so 30s just
                                         # bounds the re-check cost in those rare cases. (#4392)
my $STASH_CACHE_DEFAULT_INTERVAL = 300;  # mirrors Everything::DataStash's base interval default

sub _stash_interval
{
  my ($this, $stash_name) = @_;
  return $this->{_stash_interval_cache}{$stash_name} //= do {
    my $class = "Everything::DataStash::$stash_name";
    my $iv = eval {
      (my $path = "$class.pm") =~ s{::}{/}g;
      require $path;
      $class->interval;
    };
    (defined $iv && !ref $iv && $iv > 0) ? $iv : $STASH_CACHE_DEFAULT_INTERVAL;
  };
}

sub cached_stash
{
  my ($this, $stash_name) = @_;
  my $now   = time();
  my $entry = $this->{_stash_cache}{$stash_name};

  # Hit: still inside the window -- no node fetch, no decode, no version query.
  if($entry && $now < $entry->{next_check})
  {
    $this->{_stash_stats}{$stash_name}{hits}++;
    return $entry->{data};
  }

  # Expiry (or first read): consult the source's last_update once.
  my $stashnode = $this->getNode($stash_name, 'datastash') or return;
  my $src_last_update = $this->getNodeParam($stashnode, 'last_update') || 0;
  my $interval = $this->_stash_interval($stash_name);

  if($entry && $src_last_update <= $entry->{last_update})
  {
    # delta == 0: cron hasn't regenerated yet -- keep the decode, retry after the grace.
    $this->{_stash_stats}{$stash_name}{grace}++;
    $entry->{next_check} = $now + $STASH_CACHE_GRACE;
    return $entry->{data};
  }

  # delta > 0 (or first populate): re-decode and SELF-TUNE the window to the OBSERVED refresh
  # cadence. The gap between this last_update and the previous one is how often the cron
  # ACTUALLY regenerates this stash -- which can be longer than the stash's declared interval
  # (a 60s-interval stash on the 120s datastash cron really refreshes every ~120s). Keying the
  # window on the declared interval expires it a full cron-cycle early and burns grace
  # re-checks every read in the gap. Floor at the declared interval (first cycle, no prior to
  # measure); cap at 2x to bound a one-off gap after a cron outage. (#4392)
  $this->{_stash_stats}{$stash_name}{decodes}++;
  my $data = JSON->new->decode($stashnode->{vars});
  my $observed = ($entry && $entry->{last_update}) ? ($src_last_update - $entry->{last_update}) : 0;
  my $ttl = $observed > $interval ? $observed : $interval;
  $ttl = 2 * $interval if $ttl > 2 * $interval;
  my $next = $src_last_update + $ttl;
  $next = $now + $STASH_CACHE_GRACE if $next <= $now + $STASH_CACHE_GRACE;
  $this->{_stash_cache}{$stash_name} = {
    data        => $data,
    last_update => $src_last_update,
    next_check  => $next,
  };
  return $data;
}

# Per-worker cached_stash effectiveness, for [Cache Dump] / prod evaluation. The counters
# persist across entry re-decodes (kept in {_stash_stats}, not the entry); the live entry
# supplies the cached size + age. hit_rate near 100% means the TTL window is doing its job;
# a high `decodes` relative to `hits` means the window is too short for the request rate, and
# a high `grace` means the cron is regenerating late (delta==0 re-checks).
sub cached_stash_stats
{
  my ($this) = @_;
  my $now   = time();
  my $stats = $this->{_stash_stats} || {};
  my $cache = $this->{_stash_cache} || {};
  my (@rows, $TH, $TD, $TG);
  for my $name (sort keys %$stats)
  {
    my $s = $stats->{$name};
    my ($h, $d, $g) = ($s->{hits} || 0, $s->{decodes} || 0, $s->{grace} || 0);
    my $tot = $h + $d + $g;
    my $e = $cache->{$name};
    push @rows, {
      name          => $name,
      hits          => int($h),
      decodes       => int($d),
      grace         => int($g),
      hit_rate      => $tot ? sprintf("%.1f", 100 * $h / $tot) : "0.0",
      cached        => $e ? 1 : 0,
      bytes         => $e ? length(JSON->new->encode($e->{data})) : 0,
      age           => $e ? $now - $e->{last_update} : -1,
      next_check_in => $e ? $e->{next_check} - $now : -1,
    };
    $TH += $h; $TD += $d; $TG += $g;
  }
  my $GT = ($TH || 0) + ($TD || 0) + ($TG || 0);
  return {
    stashes => \@rows,
    totals  => {
      hits     => int($TH || 0),
      decodes  => int($TD || 0),
      grace    => int($TG || 0),
      hit_rate => $GT ? sprintf("%.1f", 100 * ($TH || 0) / $GT) : "0.0",
    },
  };
}

# stash_content_version($name) -- a CONTENT fingerprint of a datastash, for a derived memoize
# (e.g. the guest front page) to key on. We can't key on last_update: the cron re-stamps it
# every cycle even when the regenerated content is byte-identical, which would churn the
# memoize needlessly. So we key on the data itself, canonically encoded (sorted keys -- the
# cron regenerates in a fresh process each run, so raw-JSON key order is unstable across runs;
# canonical makes identical content produce an identical string). Cached on the cached_stash
# entry and recomputed only on a re-decode, so the encode cost is once-per-cron-refresh, not
# per request. Returns '' if the stash is absent. (#4392)
sub stash_content_version
{
  my ($this, $stash_name) = @_;
  my $e = $this->{_stash_cache}{$stash_name};
  unless ($e) {
    $this->cached_stash($stash_name);
    $e = $this->{_stash_cache}{$stash_name} or return '';
  }
  return $e->{content_version} //= JSON->new->canonical->encode($e->{data});
}

# memoized_build($key, $version, $build) -- per-worker cache of a derived, NON-personalized
# value (e.g. the guest front page's assembled contentData -- ~40-70 queries rebuilt
# identically per guest). Returns the cached value while $version is unchanged; rebuilds
# (calling the $build coderef) when $version differs or on cold start. Pass $version as a
# string composed from the source data's freshness (e.g. feed last_updates joined) -- an
# undef $version disables caching (always rebuilds). The build's return is held as-is and
# shared across requests, so it MUST be non-personalized + treated read-only by callers.
# Tracks hits/builds for [Cache Dump] (memoized_build_stats).
sub memoized_build
{
  my ($this, $key, $version, $build) = @_;
  my $entry = $this->{_memo_cache}{$key};
  if ($entry && defined($version) && defined($entry->{version}) && $entry->{version} eq $version)
  {
    $this->{_memo_stats}{$key}{hits}++;
    return $entry->{data};
  }
  $this->{_memo_stats}{$key}{builds}++;
  my $data = $build->();
  $this->{_memo_cache}{$key} = { version => $version, data => $data, built => time() };
  return $data;
}

# Per-worker memoized_build effectiveness, for [Cache Dump] / prod evaluation.
sub memoized_build_stats
{
  my ($this) = @_;
  my $now   = time();
  my $stats = $this->{_memo_stats} || {};
  my $cache = $this->{_memo_cache} || {};
  my @rows;
  for my $key (sort keys %$stats)
  {
    my $s = $stats->{$key};
    my ($h, $b) = ($s->{hits} || 0, $s->{builds} || 0);
    my $tot = $h + $b;
    my $e = $cache->{$key};
    push @rows, {
      name     => $key,
      hits     => int($h),
      builds   => int($b),
      hit_rate => $tot ? sprintf("%.1f", 100 * $h / $tot) : "0.0",
      cached   => $e ? 1 : 0,
      age      => ($e && $e->{built}) ? $now - $e->{built} : -1,
    };
  }
  return \@rows;
}

#############################################################################
#	GroupCache code
#############################################################################

sub hasGroupCache {
	my $this = shift;
	return $this->{cache}->hasGroupCache(@_);
}

sub getGroupCache {
	my $this = shift;
	return $this->{cache}->getGroupCache(@_);
}

sub groupCache {
	my $this = shift;
	return $this->{cache}->groupCache(@_);
}

sub groupUncache {
	my $this = shift;
	return $this->{cache}->groupUncache(@_);
}

sub existsInGroupCache {
	my $this = shift;
	return $this->{cache}->existsInGroupCache(@_);
}

sub nodegroupRankColumn {
  return 'nodegroup_rank';
}

#############################################################################
#	End of Package
#############################################################################

1;
