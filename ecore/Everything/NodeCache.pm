package Everything::NodeCache;

#############################################################################
#
#	Everything::NodeCache
#
#		A module for creating and maintaining a persistant cache of nodes
#		The cache can have a size limit and only caches nodes of specific
#		types.
#
#		Each httpd runs in its own fork and memory space so we cannot
#		share the cache info across httpd's (even if we could, it wouldn't
#		work for multiple web server machines).  So each httpd keeps a
#		cache for itself.  A problem arises when one httpd process modifies
#		a node that another process has in its cache.  How does that other
#		httpd process know that what it has in its cache is stale?
#
#		Well, we keep a "temporary" db table named 'version' (its temporary
#		in the sense that its only needed for caching and if you drop it,
#		we just create a new one).  Each time a node is updated in the db,
#		we increment the version number in the 'version' table.  When
#		a node is retrieved from the cache, we compare the cached version
#		to the global version in the db table.  If they are the same, we
#		know that the node has not changed since we cached it.  If it is
#		different, we know that the cached node is stale.
#
#		Theoretical performance of this cache is O(log n) where n is the
#		number of versions in the 'version' table.  Perl hash lookups are
#		O(1) (what we do to find the node), and db table lookups for
#		primary keys are O(log n) (what we do to verify that the node is
#		not stale).  So we have a O(1) + O(log n) = O(log n).
#
#		A possible issue that we might need to deal with in the future,
#		is the fact that entries to the version table do not get removed.
#		So potentially, the version table could grow to be the number of
#		nodes in the system.  A way to temporarily fix this problem right
#		now would be to delete rows from the version table where the
#		version is less than a certain value (say 50), that would remove
#		all of the little used nodes from the version table.
#		
#############################################################################

use strict;
use warnings;
use Everything;
use Everything::CacheQueue;
use Everything::NodeBase;

## no critic (ProhibitAutomaticExportation)

sub BEGIN
{
	use Exporter();
	use vars qw($VERSION @ISA @EXPORT @EXPORT_OK %EXPORT_TAGS);
	@ISA=qw(Exporter);
	@EXPORT = qw(
		setCacheSize
		getCacheSize
		cacheNode
		removeNode
		getCachedNodeById
		getCachedNodeByName
		dumpCache);
}



#############################################################################
#	Sub
#		new
#
#	Purpose
#		Constructor for this "object".
#
#	Parameters
#		$nodeBase - the Everything::NodeBase that we should use for database
#			access.
#		$maxSize - the maximum number of nodes that this cache should hold.
#			-1 if unlimited.  If you have a large everything implementation,
#			setting this to -1 would be bad.
#
#	Returns
#		The newly constructed module object
#
sub new
{
	my ($packageName, $nodeBase) = @_;
	my $this = {};

	bless $this, $packageName;

	$this->{maxSize} = $Everything::CONF->nodecache_size;
	$this->{nodeBase} = $nodeBase;

	$this->{nodeQueue} = Everything::CacheQueue->new();

	$this->createVersionTable();

	# We will keep different hashes for ids and name/type combos
	$this->{typeCache} = {};
	$this->{idCache} = {};
	$this->{version} = {};
	$this->{verified} = {};
	$this->{typeVerified} = {};
	$this->{typeVersion} = {};
        $this->{groupCache} = {};

	# node_ids loaded from the committed hydration bundle (#4423): permanent +
	# version-exempt (isSameVersion short-circuits, so they never hit the version table).
	$this->{hydrationExempt} = {};

	$this->{paramcache} = {};

	# Cache statistics tracking (per-process)
	$this->{stats} = {
		hits => {},        # hits by typename
		misses => {},      # misses by typename
		evictions => {},   # evictions by typename
		stale => {},       # version mismatches by typename
	};

	return $this;
}

#############################################################################
#	Sub
#		createVersionTable
#
#	Purpose
#		Check to see if the version table exists, and if it does not,
#		create it!
#
#	Returns
#		Nothing of value.
#
sub createVersionTable{
	my ($this) = @_;

	if(not $this->{nodeBase}->tableExists("version"))
	{
		# The global version table does not exist, we need to create it.
		my $createTable;
		my $dbh = $this->{nodeBase}->getDatabaseHandle();

		$createTable = "create table version (";
		$createTable .= "version_id int(11) default '0' not null, ";
		$createTable .= "version int(11) default '1' not null, ";
		$createTable .= "primary key (version_id))";

		$dbh->do($createTable);
	}

	return;
}


#############################################################################
#	Sub
#		setCacheSize
#
#	Purpose
#		Change the max size of the cache.  If the size is set lower than
#		the current number of nodes in the cache, the least used nodes will
#		be removed to get the cache size down to the new max.
#
#	Parameters
#		$newMaxSize - the new size of the cache.
#
sub setCacheSize
{
	my ($this, $newMaxSize) = @_;

	$this->{maxSize} = $newMaxSize;
	return $this->purgeCache();
}


#############################################################################
#	Sub
#		getCacheSize
#
#	Purpose
#		Returns the number of nodes in the cache (the size).
#
sub getCacheSize
{
	my ($this) = @_;
	my $size;

	$size = $this->{nodeQueue}->getSize();

	return $size;
}


#############################################################################
#	Sub
#		getCachedNodeByName
#
#	Purpose
#		Query the cache to see if it has the node of the given title and
#		type.  The type is required, otherwise we would need to return lists,
#		and lists from a cache are most likely not going to be complete.
#
#	Parameters
#		$title - the string title of the node we are looking for
#		$typename - the nodetype name (ie 'node') of the type that we are
#			looking for
#
#	Returns
#		A $NODE hashref if we have it in the cache, otherwise undef.
#
sub getCachedNodeByName
{
	my ($this, $title, $typename) = @_;
	my $data;
	my $NODE;

	return if(not defined $typename);

	if(defined $this->{typeCache}{$typename}{$title})
	{
		$data = $this->{typeCache}{$typename}{$title};
		$NODE = $this->{nodeQueue}->getItem($data);

		if ($$NODE{title} ne $title) {
			delete $this->{typeCache}{$typename}{$title};
			$this->{stats}{misses}{$typename}++;
			return;
		}
		if($this->isSameVersion($NODE)) {
			$this->{stats}{hits}{$typename}++;
			return $NODE;
		}
		# Version mismatch - stale cache entry
		$this->{stats}{stale}{$typename}++;
		return;
	}
	$this->{stats}{misses}{$typename}++;
	return;
}


#############################################################################
#	Sub
#		getCachedNodeById
#
#	Purpose
#		Query the cache for a node with the given id
#
#	Parameters
#		$id - the id of the node we are looking for
#
#	Returns
#		A node hashref if we find anything, otherwise undef
#
sub getCachedNodeById
{
	my ($this, $id) = @_;
	my $data;
	my $NODE;

	if(defined $this->{idCache}{$id})
	{
		$data = $this->{idCache}{$id};
		$NODE = $this->{nodeQueue}->getItem($data);

		if($this->isSameVersion($NODE)) {
			$this->{stats}{hits}{'_by_id'}++;
			return $NODE;
		}
		# Version mismatch - stale cache entry
		$this->{stats}{stale}{'_by_id'}++;
		return;
	}
	# A miss has no type to count it under (we don't know it yet), so every lookup by id is
	# counted under _by_id; the per-type rows are the lookups by title.
	$this->{stats}{misses}{'_by_id'}++;
	return;
}


#############################################################################
#	Sub
#		cacheNode
#
#	Purpose
#		Given a node, put it in the cache
#
#	Parameters
#		$NODE - the node hashref to put in the cache
#		$permanent - True if this node is to never be removed from the
#			cache when purging.
#		$version - (optional) the version to stamp it with. A caller that has just read the node
#			from the database passes the version it read BEFORE reading the node's rows
#			(peekGlobalVersion): a change committed between the two reads then shows up as a
#			mismatch on the next check. Reading the version afterwards instead would stamp the
#			old rows with the new version, and this worker would serve them as current.
#			0 means the node had no version row yet: it's stamped so that its first check
#			reloads it, as before #4735 (getGlobalVersion creates the row on that check). Code
#			that creates a node and then fixes up its rows without a version bump relies on that.
#			Without $version, the current version is read here.
#
sub cacheNode
{
	my ($this, $NODE, $permanent, $version) = @_;
	my ($type, $title) = ($$NODE{type}{title}, $$NODE{title});
	my $data;

	if(defined ($this->{idCache}{$$NODE{node_id}}))
	{
		# This node is already in the cache, lets remove it (this will get
		# rid of the old stale data) and reinsert it into the cache.
		$this->removeNode($NODE);

		# If we are removing a node that already existed, it is because it
		# has been updated.  We need to increment the global version.
		#$this->incrementGlobalVersion($NODE)
	}

	# Add the NODE to the queue.  This puts the newly cached node at the
	# end of the queue.
	$data = $this->{nodeQueue}->queueItem($NODE, $permanent);

	# Store hash keys for its "name" and numeric Id, and set the version.
	$this->{typeCache}{$type}{$title} = $data;
	$this->{idCache}{$$NODE{node_id}} = $data;
	$this->{version}{$$NODE{node_id}} = defined $version ? ($version || -1) : $this->getGlobalVersion($NODE);

	$this->purgeCache();

	return 1;
}

#############################################################################
#	Sub		hydrateNode
#
#	Insert a fully-reconstructed core node from the committed hydration bundle
#	(#4423) as a PERMANENT, VERSION-EXEMPT cache resident: never evicted, never
#	version-checked. Unlike cacheNode this does NOT call getGlobalVersion -- the
#	point is to serve these without touching the DB. {type} must already be attached.
#
sub hydrateNode
{
	my ($this, $NODE) = @_;
	return unless(ref $NODE && $$NODE{node_id} && $$NODE{type} && defined $$NODE{title});

	my ($type, $title) = ($$NODE{type}{title}, $$NODE{title});

	$this->removeNode($NODE) if(defined $this->{idCache}{$$NODE{node_id}});

	my $data = $this->{nodeQueue}->queueItem($NODE, 1);   # permanent
	$this->{typeCache}{$type}{$title} = $data;
	$this->{idCache}{$$NODE{node_id}}  = $data;
	$this->{version}{$$NODE{node_id}}  = 0;   # never compared (exempt)
	$this->{hydrationExempt}{$$NODE{node_id}} = 1;

	return 1;
}

#############################################################################
#	Sub		loadHydrationCache
#
#	Load the committed core-node bundle (#4423) into this worker's cache as
#	permanent, version-exempt residents. Read the flat JSON array, re-inflate each
#	node's {type} from the bundled nodetypes (all nodetypes are static_cache -> in the
#	bundle), and hydrateNode() them. Best-effort: a missing/malformed bundle logs a
#	warning and leaves the normal DB path in place. Returns the count loaded.
#
# printLog delegates to $APP, which is not wired up yet when the loader runs from
# NodeBase::new (before initEverything sets $APP); fall back to warn so a startup
# log line never crashes the worker.
sub _hydrationLog
{
	my ($msg) = @_;
	eval { Everything::printLog($msg); 1 } or warn "$msg\n";
	return;
}

sub loadHydrationCache
{
	my ($this, $path) = @_;
	$path ||= $ENV{E2_HYDRATION_CACHE_PATH} || '/var/everything/hydration/hydration_cache.json';

	require JSON;
	my $nodes = eval {
		open(my $fh, '<:raw', $path) or die "cannot read $path: $!\n";
		local $/ = undef;
		my $json = <$fh>;
		close($fh);
		JSON::decode_json($json);
	};
	if($@ || ref $nodes ne 'ARRAY')
	{
		_hydrationLog("hydration cache NOT loaded ($path): ".($@ || 'bundle is not a JSON array'));
		return 0;
	}

	# Pass 1: index the bundle by node_id so we can resolve each node's type.
	my %by_id = map { $$_{node_id} => $_ } @$nodes;

	# Pass 2: re-attach {type} (the nodetype node, keyed by type_nodetype) + insert.
	my $count = 0;
	foreach my $NODE (@$nodes)
	{
		my $type = $by_id{ $$NODE{type_nodetype} };
		next unless($type);
		$$NODE{type} = $type;
		$count++ if($this->hydrateNode($NODE));
	}

	# Pass 3: repair hydrated nodetypes (#4444). The bundle captured some nodetypes
	# mid-construction -- resolvedInheritance is set but the DERIVED fields
	# (sqltablelist / tableArray) are empty. getType()'s guard,
	# "if(not exists resolvedInheritance)", then treats them as fully resolved and
	# never re-derives, so getNodeCursor/constructNode omit the type-table join and
	# build every node of that type MISSING its type-table columns (datastash.vars,
	# user.experience -> written back NULL, achievement queries -> 1054). Strip the
	# stale derived fields off each hydrated nodetype so getType re-derives them, on
	# demand, from the reliable raw fields (sqltable, extends_nodetype).
	foreach my $NODE (@$nodes)
	{
		next unless(($$NODE{type_nodetype} // 0) == 1);
		delete @{$NODE}{qw(resolvedInheritance sqltablelist tableArray)};
	}

	# Re-point each hydrated CONTENT node's {type} at the now-resolvable nodetype
	# (#4446). updateNode reads $NODE->{type}{tableArray} DIRECTLY to decide which
	# type tables to write, and the strip above left the pass-2 {type} pointing at
	# the stripped nodetype object -- so an update of a hydrated node (e.g. a setting)
	# would skip its type-table columns. getType() re-derives + returns the resolved
	# nodetype. Nodetype nodes are skipped: their pass-2 {type} is the 'nodetype'
	# nodetype (node_id 1) and is already correct; re-pointing them would clobber
	# node_id 1's self-reference.
	foreach my $NODE (@$nodes)
	{
		next if(($$NODE{type_nodetype} // 0) == 1);
		$$NODE{type} = $this->{nodeBase}->getType($$NODE{type_nodetype});
	}

	# Dev guard: verify the just-loaded bundle against the live DB (opt-in, dev-only --
	# it does an uncached fetch per node). Catches a committed bundle that has drifted.
	$this->_hydrationDriftCheck($nodes)
		if($count && $Everything::CONF->environment eq 'development' && $ENV{E2_HYDRATION_VERIFY});

	_hydrationLog("hydration cache loaded: $count core nodes from $path");
	return $count;
}

#############################################################################
#	Sub		_hydrationDriftCheck
#
#	Dev guard: compare each just-loaded bundle node against a fresh, UNCACHED DB
#	fetch and warn on drift, so a stale committed bundle is caught. Fetches with
#	'nocache' so it never evicts/replaces the hydration residents. Compares only the
#	identity + code-content fields (title, type, doctext); volatile fields (counters,
#	timestamps) and the sanitized secrets are intentionally ignored. Opt-in + dev-only.
#
sub _hydrationDriftCheck
{
	my ($this, $nodes) = @_;
	my @drift;
	foreach my $B (@$nodes)
	{
		my $D = $this->{nodeBase}->getNodeById($$B{node_id}, 'nocache');
		if(not $D) { push @drift, "$$B{node_id} ($$B{title}): not in DB"; next; }
		foreach my $f (qw(title type_nodetype doctext))
		{
			my $bv = defined $$B{$f} ? $$B{$f} : '';
			my $dv = defined $$D{$f} ? $$D{$f} : '';
			if($bv ne $dv) { push @drift, "$$B{node_id} ($$B{title}): $f differs"; last; }
		}
	}
	if(@drift)
	{
		my @show = @drift[0 .. ($#drift > 9 ? 9 : $#drift)];
		_hydrationLog("hydration DRIFT vs DB: ".scalar(@drift)." node(s) -- ".join("; ", @show).($#drift > 9 ? " ..." : ""));
	}
	else
	{
		_hydrationLog("hydration cache verified against DB: ".scalar(@$nodes)." nodes match");
	}
	return \@drift;
}

#############################################################################
#	Sub
#		removeNode
#
#	Purpose
#		Remove a node from the cache.  Usually needed when a node is deleted.
#
#	Parameters
#		$NODE - the node in which to remove from the cache
#
#	Returns
#		The NODE removed from the cache, undef if the node was not in
#		the cache.
#
sub removeNode
{
	my ($this, $NODE) = @_;
	my $data = $this->removeNodeFromHash($NODE);
	return $this->{nodeQueue}->removeItem($data);
}


#############################################################################
#	Sub
#		flushCache
#
#	Purpose
#		Remove all nodes from this cache.  Since each httpd process is
#		in its own separate memory space, this will only flush the cache
#		for this particular httpd process.
#
sub flushCache
{
	my ($this) = @_;

	# Delete all the stuff that we were hanging on to.
	undef $this->{nodeQueue};
	undef $this->{typeCache};
	undef $this->{idCache};
	undef $this->{version};
	undef $this->{paramcache};
	undef $this->{groupCache};

	$this->{nodeQueue} = Everything::CacheQueue->new();
	$this->{typeCache} = {};
	$this->{idCache} = {};
	$this->{version} = {};
	$this->{paramcache} = {};
	$this->{groupCache} = {};

	return;
}


#############################################################################
#	Sub
#		flushCacheGlobal
#
#	Purpose
#		This flushes the global cache by dropping the global version table.
#		In doing so, the version of the nodes that the various httpd's have
#		cached will no longer match the global verison, which will cause
#		nodes to get thrown out when they go to get used.  This will probably
#		only be needed for debugging (since 'kill -HUP' on the web server
#		will clear the caches anyway), or when a cache flush is needed for
#		nodetypes.
#
sub flushCacheGlobal
{
	my ($this) = @_;
	my $dbh = $this->{nodeBase}->getDatabaseHandle();

	$this->flushCache();

	$dbh->do("update version set version=version+1");
	return;
}


#############################################################################
#	Sub
#		dumpCache
#
#	Purpose
#		Get a dump of all the nodes that are in the cache (primarily
#		useful for debugging or system stats)
#
#	Returns
#		A reference to an array that contains all of the nodes in the
#		cache.  Useful for debugging.
#
sub dumpCache
{
	my ($this) = @_;
	my $queue = $this->{nodeQueue}->listItems();

	return $queue;
}

sub getCachedNodeParam
{
	my ($this, $N, $param) = @_;
	return unless defined($N);
	return unless defined($param);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $N eq '')
	{
		$node_id = $N;
	}else{
		$node_id = $N->{node_id};
	}
	return unless $node_id;


	if(exists($this->{paramcache}->{$node_id}))
	{
		if(exists($this->{paramcache}->{$node_id}->{$param}))
		{
			return $this->{paramcache}->{$node_id}->{$param};
		}else{
			return;
		}
	}else{
		return;
	}
}

sub setCachedNodeParam
{
	my ($this, $N, $param, $value) = @_;
	return unless defined($N);
	return unless defined($param);
	return unless defined($value);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $N eq '')
	{
		$node_id = $N;
	}else{
		$node_id = $N->{node_id};
	}
	return unless $node_id;

	if(!exists($this->{paramcache}->{$node_id}))
	{
		$this->{paramcache}->{$node_id} = {};
	}

	$this->{paramcache}->{$node_id}->{$param} = $value;

	return $value;
}

sub deleteCachedNodeParam
{
	my ($this, $N, $param) = @_;
	return unless defined($N);
	return unless defined($param);

	my $node_id;
	# We want to avoid using getNode here, just go with the node_id if we have it;

	if(ref $N eq '')
	{
		$node_id = $N;
	}else{
		$node_id = $N->{node_id};
	}
	return unless $node_id;


	if(exists($this->{paramcache}->{$node_id}))
	{
		delete $this->{paramcache}->{$node_id}->{$param};
	}

	return $param;
}

#############################################################################
# "Private" module subroutines - users of this module should never call these
#############################################################################


#############################################################################
#	Sub
#		purgeCache
#
#	Purpose
#		Remove nodes from cache until the size is under the max size.
#		The nodes removed are the least used nodes in the cache.
#
sub purgeCache
{
	my ($this) = @_;

	# We can't have the number of permanent items in the cache be the
	# same or greater than the maxSize.  This would cause an infinite
	# loop here.  So, if we determine that the number of permanent items
	# is greater than or equal to our max size, we will double the cache
	# size.  In general practice, the number of permanent nodes should
	# be small.  So, this is only for cases where the cache size is set
	# unusually small.
	if($this->{nodeQueue}->{numPermanent} >= $this->{maxSize})
	{
		$this->setCacheSize($this->{maxSize} * 2);
	}

	while (($this->{maxSize} > 0) &&
		($this->{maxSize} < $this->getCacheSize()))
	{
		# We need to remove the least used node from our cache to keep
		# the cache size under the maximum.
		my $leastUsed = $this->{nodeQueue}->getNextItem();

		$this->removeNodeFromHash($leastUsed, 1);  # 1 = is_eviction
	}

	return 1;
}


#############################################################################
#	Sub
#		removeNodeFromHash
#
#	Purpose
#		Remove a node from the cache hash.
#
#	Parameters
#		$NODE - the node to remove.
#
#	Returns
#		The node data, if it was removed.  Undef otherwise.
#
sub removeNodeFromHash
{
	my ($this, $NODE, $is_eviction) = @_;
	my ($type, $title) = ($$NODE{type}{title}, $$NODE{title});

	if (defined $this->{idCache}{$$NODE{node_id}})
	{
		my $data = $this->{typeCache}{$type}{$title};

		# Track evictions (when removed due to cache pressure, not explicit removal)
		if ($is_eviction) {
			$this->{stats}{evictions}{$type}++;
		}

		# Break circular reference: nodetype nodes have $NODE->{type} = $NODE
		# This prevents memory leaks when nodes are evicted from cache
		if (ref($$NODE{type}) eq 'HASH' && $$NODE{type} == $NODE) {
			delete $$NODE{type};
		}

		# Remove this hash entry
		delete ($this->{typeCache}{$type}{$title});
		delete ($this->{idCache}{$$NODE{node_id}});
		delete ($this->{version}{$$NODE{node_id}});
		delete ($this->{paramcache}{$$NODE{node_id}});
		delete ($this->{groupCache}{$$NODE{node_id}});

		return $data;
	}

	return;
}



#############################################################################
#	Sub
#		getGlobalVersion
#
#	Purpose
#		Get the version number of this node from the global version db table.
#
#	Parameters
#		$NODE - the node for which we want the version number.
#
#	Returns
#		The version number -- will be 1 if this added it to the table.
#
sub getGlobalVersion
{
	my ($this, $NODE) = @_;
	my %version;
	my $ver;

	$ver = $this->{nodeBase}->sqlSelect('version', 'version',
		"version_id=$$NODE{node_id}");

	if( (not defined $ver) || (not $ver) )
	{
		# Idempotent insert: a concurrent process may have created this row
		# between our SELECT above and here. A plain INSERT would then die on a
		# duplicate 'version' PRIMARY key; ON DUPLICATE KEY UPDATE (a no-op here)
		# makes the first-version insert race-safe under `prove -j`. See
		# incrementGlobalVersion for the same fix on the write path.
		$this->{nodeBase}->sqlInsert('version',
			{ version_id => $$NODE{node_id}, version => 1 },
			{ -version_id => 'version_id' } );

		#$ver = 0;
	}

	return $ver;
}


#############################################################################
#	Sub
#		isSameVersion
#
#	Purpose
#		Check to see that this node has the same version number as the other
#		httpd processes (that is, check the version db table).
#
#	Parameters
#		$NODE - the node in question.
#
#	Returns
#		1 if the version is the same, 0 if not.
#
sub isSameVersion
{
	my ($this, $NODE) = @_;

	# Guard against nodes with missing type data (can happen during bootstrap)
	my $type_title = $$NODE{type} ? $$NODE{type}{title} : undef;
	my $type_id = $$NODE{type} ? $$NODE{type}{node_id} : undef;

	# Skip version check entirely for static_cache types.
	# These are "code nodes" that only change via deployment.
	return 1 if($type_title && exists $Everything::CONF->static_cache->{$type_title});

	# Hydration-bundle residents (#4423) are loaded from disk at startup and only
	# change at deploy -- treat like static_cache regardless of type (covers the one
	# non-static member, Guest User).
	return 1 if(exists $$this{hydrationExempt}{$$NODE{node_id}});

	return 1 if($type_id && exists $$this{typeVerified}{$type_id});
	return 1 if(exists $$this{verified}{$$NODE{node_id}});

	my $ver = $this->getGlobalVersion($NODE);

	if($ver == $this->{version}{$$NODE{node_id}}) {
		$$this{verified}{$$NODE{node_id}} = 1;
	    return 1;
	}

	# Version mismatch - also invalidate groupCache for this node.
	# This ensures usergroup membership changes propagate correctly.
	delete $this->{groupCache}{$$NODE{node_id}};

	return 0;
}


#############################################################################
#	Sub
#		incrementGlobalVersion
#
#	Purpose
#		This increments the version associated with the given node in
#		the db table.  This is used to let the other processes know that
#		a node has changed (different version).
#
#	Parameters
#		$NODE - the node in which to increment the version for.
#
sub incrementGlobalVersion
{
	my ($this, $NODE) = @_;

	# Atomic upsert: initialize the row at version 1 on a node's first
	# versioning, otherwise bump it. The former check-then-insert (UPDATE, and
	# if 0 rows INSERT) raced two concurrent processes into a duplicate-PK die
	# on the 'version' PRIMARY key -- both saw no row and both INSERTed
	# version_id=N. That uncaught die is the systemic cause of random tests
	# dying in teardown under `prove -j`. ON DUPLICATE KEY UPDATE collapses it
	# to one race-free statement with identical semantics (absent -> 1,
	# present -> version+1).
	$this->{nodeBase}->sqlInsert('version',
		{ version_id => $$NODE{node_id}, version => 1 },
		{ -version => 'version + 1' });
	return $this->{nodeBase}->sqlUpdate('typeversion', {-version => 'version+1'}, "typeversion_id=".$$NODE{type}{node_id}) if $this->{nodeBase}->sqlSelect("version", "typeversion", "typeversion_id=".$$NODE{type}{node_id});
        return;
}

#############################################################################
#	Sub
#		peekGlobalVersion
#
#	Purpose
#		The version of the node with this id, or 0 if it has no version row.
#		Unlike getGlobalVersion this never creates the row, so it can be read
#		for an id before knowing whether the node exists.
#
sub peekGlobalVersion
{
	my ($this, $node_id) = @_;
	return $this->{nodeBase}->sqlSelect('version', 'version', 'version_id=' . int($node_id)) || 0;
}


#############################################################################
#	Sub
#		bumpVersionAndRecache
#
#	Purpose
#		Call after this worker has changed a node's rows, in place of
#		incrementGlobalVersion followed by cacheNode. Bumps the node's version
#		so every other worker reloads it. This worker keeps $NODE as its
#		current copy only if its bump was the only change since its cached
#		copy was stamped: the version went from that stamp to exactly one
#		more. Otherwise another process changed the node too, and $NODE may
#		not have that change, so it's dropped and the next read reloads it.
#		(Re-stamping it with whatever version is there now would mark a copy
#		missing the other change as current.)
#
#	Returns
#		1 if $NODE was kept as this worker's current copy, 0 if dropped.
#
sub bumpVersionAndRecache
{
	my ($this, $NODE) = @_;
	my $node_id = $$NODE{node_id};

	# Hydration-bundle residents (Guest User and the core nodes, #4423) are never version-checked,
	# so their stamp means nothing: keep the old behaviour for them.
	if (exists $this->{hydrationExempt}{$node_id})
	{
		$this->incrementGlobalVersion($NODE);
		$this->cacheNode($NODE);
		return 1;
	}

	my $was_cached = defined $this->{idCache}{$node_id};
	# -1 (no version row when loaded, see cacheNode) is version 0 here: a new node's first bump
	# takes it to 1, and the copy just written is kept, as before.
	my $stamp = $this->{version}{$node_id} // 0;
	$stamp = 0 if $stamp < 0;

	$this->incrementGlobalVersion($NODE);
	my $now = $this->peekGlobalVersion($node_id);

	if ($was_cached && $now == $stamp + 1)
	{
		$this->cacheNode($NODE, undef, $now);
		return 1;
	}

	# Drop whatever this worker has cached for the node (by its cached copy, whose title keys the
	# name index, in case $NODE is a different copy or was renamed).
	if ($was_cached)
	{
		my $cached = $this->{nodeQueue}->getItem($this->{idCache}{$node_id});
		$this->removeNode($cached || $NODE);
	}
	return 0;
}

sub clearSessionCache
{
  my ($this) = @_;
  return $this->resetCache();
}



#############################################################################
#	Sub
#		resetCache
#
#	Purpose
#		We only want to check the version a maximum of once per page load.
#		The "verified" hash keeps track of what nodes we have checked the
#		version of so far.  This should be called for each page load to
#		clear this hash out.
#
#		This also handles typeVersions -- the table must be rebuilt each
#		pageload, if 
#
sub resetCache
{
  my ($this) = @_;

  $this->{paramcache} = {};
  $this->{verified} = {};
  $this->{typeVerified} = {};

  # DISABLED December 2025: typeversion bulk invalidation adds per-pageload
  # database overhead for a feature rarely used. Individual node versioning
  # via the `version` table handles invalidation correctly. The static_cache
  # optimization already skips version checks for code-backed types.
  # If no performance issues arise, this code can be fully removed.
  #
  # my %newVersion = ();
  # my @confirmTypes = ();
  #
  # if (my $csr = $this->{nodeBase}->sqlSelectMany('*', "typeversion"))
  # {
  #   while (my $N = $csr->fetchrow_hashref)
  #   {
  #     if (exists $this->{typeVersion}{$$N{typeversion_id}})
  #     {
  #       if ($this->{typeVersion}{$$N{typeversion_id}} == $$N{version})
  #       {
  #         $this->{typeVerified}{$$N{typeversion_id}} = 1;
  #       } else {
  #         push @confirmTypes, $$N{typeversion_id};
  #       }
  #     } else {
  #       push @confirmTypes, $$N{typeversion_id};
  #     }
  #
  #     $newVersion{$$N{typeversion_id}} = $$N{version};
  #   }
  #   $csr->finish;
  # }
  #
  # foreach my $nodetype_id (@confirmTypes)
  # {
  #   my $typename = $this->{nodeBase}->sqlSelect('title', 'node', "node_id=$nodetype_id");
  #   foreach my $nodename (keys %{ $this->{typeCache}{$typename} })
  #   {
  #     my $NODE = $this->{nodeQueue}->getItem($this->{typeCache}{$typename}{$nodename});
  #     if (not $this->isSameVersion($NODE))
  #     {
  #       $this->removeNode($NODE);
  #     }
  #   }
  #
  #   $this->{typeVerified}{$nodetype_id} = 1;
  # }
  #
  # $this->{typeVersion} = \%newVersion;

  return;
}


sub hasGroupCache {
	my ($this, $NODE) = @_;

	return 0 if !defined $$NODE{node_id};
	return 1 if exists($this->{groupCache}->{$$NODE{node_id}});
	return 0;
}

sub getGroupCache {
	my ($this, $NODE) = @_;
	return if !defined $$NODE{node_id};
	return $this->{groupCache}->{$$NODE{node_id}};
}

sub groupCache {
	my ($this, $NODE, $group, $type) = @_;
	$group ||= $$NODE{group};

	return 1 if !defined $$NODE{node_id};
	return 1 if $this->hasGroupCache($NODE);
	if($type && $type eq "plain")
	{
		%{$this->{groupCache}->{$$NODE{node_id}}} = map {$_ => 1} @{$group};
	}else{
		%{$this->{groupCache}->{$$NODE{node_id}}} = map {$$_{node_id} => 1} @{$group};
	}
	return 1;
}

sub groupUncache {
	my ($this, $NODE) = @_;
	delete $this->{groupCache}->{$$NODE{node_id}};
	return 1;
}

sub existsInGroupCache {
	my ($this, $NODE, $nid) = @_;
	return 0 unless defined $nid;
	return exists($this->{groupCache}->{$$NODE{node_id}}->{$nid});
}


#############################################################################
#	Sub
#		getStats
#
#	Purpose
#		Returns cache statistics (hits, misses, evictions, stale) by nodetype.
#		Useful for monitoring cache performance and identifying high-churn types.
#
#	Returns
#		Hashref with stats data
#
sub getStats
{
	my ($this) = @_;
	return $this->{stats};
}


#############################################################################
#	Sub
#		resetStats
#
#	Purpose
#		Reset all cache statistics counters to zero.
#
sub resetStats
{
	my ($this) = @_;
	$this->{stats} = {
		hits => {},
		misses => {},
		evictions => {},
		stale => {},
	};
	return 1;
}

#############################################################################
# End of package Everything::NodeCache
#############################################################################

1;
