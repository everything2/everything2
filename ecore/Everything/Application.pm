package Everything::Application;
use strict;
use warnings;

use Everything;
use Everything::S3;
use Everything::SecurityLog qw(:events);
use Everything::Delegation::room;
use Everything::Achievements;

use DateTime;
use DateTime::Format::Strptime;
use Digest::MD5 qw(md5_hex);
use Digest::SHA ();

use Paws;
use LWP::UserAgent;

# For addNodeNote
use Scalar::Util qw(blessed);

# For rewriteCleanEscape, urlGen
use URI::Escape qw(uri_escape);

# CGI::escape parity for URL escaping. Plain uri_escape die()s on codepoints > 255;
# uri_escape_utf8 double-encodes strings that are ALREADY UTF-8 bytes. E2 feeds
# titles in BOTH shapes -- wide-flagged (from the utf8mb4 DB) and raw UTF-8 bytes --
# so match exactly what CGI::escape did: UTF-8-encode only wide strings, then escape.
# (Wide path 500'd the Atom feeds; byte path double-encoded. Pinned by t/103.)
sub _uri_escape_e2 {
    my $s = shift;
    return '' unless defined $s;
    utf8::encode($s) if utf8::is_utf8($s);
    return uri_escape($s);
}

# For getCallStack
use Devel::Caller qw(caller_args);

# For add_notification
use JSON;
use Time::HiRes ();

# For sitemap_batch_xml
use Everything::XML;

# Body-compression backends for optimally_compress_page are loaded LAZILY (see
# that sub), not here. Under PSGI/Starman the app never compresses the body
# (Apache compresses at the edge; compress_response_body() returns undef under
# E2_PSGI), so these XS modules -- ~5.5MB resident, mostly Compress::Zlib --
# would otherwise sit in every worker for nothing. require-on-use keeps them out
# of the PSGI process entirely while still working under mod_perl. asset_uri's
# pre-compressed-S3-variant selection uses best_compression_type, which is pure
# string matching and needs none of these.
use Encode;

# For updateNewWriteups
use Everything::DataStash::newwriteups;

# Type-normalizes the e2 blob at its single source (buildNodeInfoStructure) so the
# inline render and /api/pagestate emit the identical, correctly-typed contract.
use Everything::PageState;
use Everything::PureGates;

# For parse_timestamp
use Time::Local;

# For htmlScreen
use HTML::Scrubber;
use HTML::Defang;

use vars qw($PARAMS $PARAMSBYTYPE);
BEGIN {
	$PARAMS =
	{
		# Tested in 000_test_cloaking.t
		'cancloak' =>
		{
			'on' => ['user'],
			'description' => 'Grants the user a courtesy chatterbox cloaking utility',
			'assignable' => ['admin'],
			'validate' => 'set_only',
		},

		# Tested in 000_test_cloaking.t
		'level_override' =>
		{
			'on' => ['user'],
			'description' => 'Hard sets a level on a user',
			'assignable' => ['admin'],
			'validate' => 'integer',
		},
		# TODO: Add test
		'hide_chatterbox_staff_symbol' =>
		{
			'on' => ['user'],
			'description' => q{Hides the '@' or '$' symbol in the Other Users nodelet},
			'assignable' => ['admin'],
			'validate' => 'set_only',
		},

		'prevent_nuke' =>
		{
			'description' => 'Prevent the node from being nuked, via the Nuke node key',
			'assignable' => ['admin'],
			'validate' => 'set_only',
		},

		#TODO: Add test
		'allow_message_archive' =>
		{
			'on' => ['usergroup'],
			'description' => 'On usergroups, allow the messages to be archived',
			'assignable' => ['admin'],
			'validate' => 'set_only',
		},

		#TODO: Add test
		'usergroup_owner' =>
		{
			'on' => ['usergroup'],
			'description' => 'On usergroups, set the owner',
			'assignable' => ['admin'],
			'validate' => 'integer',
		},

		'prevent_vote' =>
		{
			'on' => ['e2node', 'writeup'],
			'description' => 'On e2nodes, writeups contained therein are no longer votable. On writeups, that writeup is unvotable',
			'assignable' => ['admin'],
			'validate' => 'set_only',
		},

		'allow_book_parameters' =>
		{
			'on' => ['writeup'],
			'description' => 'Mark this writeup as being about a book, allowing other parameters',
			'assignable' => ['admin'],
			'validate' => 'set_only',
		},

		# TODO: Write a validator for book isbns
		'book_isbn' =>
		{
			'on' => ['writeup'],
			'description' => 'Mark this writeup as referring to a particular book isbn-10 or isbn-13',
			'assignable' => ['admin'],
			'validate' => 'isbn',
		},

		'book_edition' =>
		{
			'on' => ['writeup'],
			'description' => 'Mark this as being about a book of a particular edition',
			'assignable' => ['admin'],
		},

		'book_numpages' =>
		{
			'on' => ['writeup'],
			'description' => 'Mark this as being about a book with a particular number of pages',
			'assignable' => ['admin'],
			'validate' => 'integer',
		},

		'book_author' =>
		{
			'on' => ['writeup'],
			'description' => 'Mark this as being about a book with this author',
			'assignable' => ['admin'],
		},
		'supported_sheet' =>
		{
			'on' => ['stylesheet'],
			'description' => 'Supported for general use',
			'assignable' => ['admin'],
			'validate' => 'integer',
		},
		'depended_upon_sheet' =>
		{
			'on' => ['stylesheet'],
			'description' => 'Sheet is protected as it is required by a supported sheet',
			'assignable' => ['admin'],
			'validate' => 'integer',
		},
		"last_update" =>
		{
			"on" => ["datastash"],
			"description" => "When the stash was last updated",
			"assignable" => ["admin"],
			"validate" => "integer"
		},
		"disable_bookmark" =>
		{
			"description" => "Prevent bookmarking on this node or type",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
		"override_disable_bookmark" =>
		{
			"description" => "Allow bookmarking on this node, even if it is disabled on the type",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
		"disable_cool" => 
		{
			"description" => "Prevent cool on this node or type",
			"assignable" => ["admin"],
			"validate" => "integer"
		},
		"override_disable_cool" =>
		{
			"description" => "Allow cool on this node, even if it is disabled on the type",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
		"disable_weblog" => 
		{
			"description" => "Prevent weblogging on this node or type",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
		"override_disable_weblog" =>
		{
			"description" => "Allow weblog on this node, even if it is disabled on the type",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
		"disable_category" =>
		{
			"description" => "Prevent adding this node or nodetype to a category",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
		"override_disable_category" =>
		{
			"description" => "Allow category on this node, even if it is disabled on the type",
			"assignable" => ["admin"],
			"validate" => "integer",
		},
	};

	foreach my $param(keys %$PARAMS)
	{
		if(exists($PARAMS->{$param}->{on}))
		{
			foreach my $type (@{$PARAMS->{$param}->{on}})
			{
				$PARAMSBYTYPE->{$type}->{$param} = $PARAMS->{$param};
			}
		}else{
			$PARAMSBYTYPE->{_ALLTYPES}->{$param} = $PARAMS->{$param};
		}
	}
}

use vars qw($PARAMVALIDATE);

$PARAMVALIDATE = 
{
	"set_only" => sub 
	{
		my ($this, $node, $user, $val) = @_;
		return if not defined $val;
		return($val == 1);	
	},
	"integer" => sub
	{
		my ($this, $node, $user, $val) = @_;
		return($val eq int($val));
	},
	"isbn" => sub
	{
		my ($this, $node, $user, $val) = @_;
		return ($val =~ /^\d{10}$/ or $val =~ /^\d{3}\-\d{10}$/);
	},
        "admin" => sub
        {
		my ($this, $node, $user, $val) = @_;
		return 1 if defined($user) and $user eq '-1';
                return 1 if defined($user) and $this->isEditor($user);
        	return 0;
	},
	"self" => sub
	{
		my ($this, $node, $user, $val) = @_;
		return $node->{node_id} == $user->{node_id};
	},
        "system" => sub
        {
                my ($this, $node, $user, $val) = @_;
		return 1 if defined($user) and $user eq '-1';
        	return 0;
	},
};

sub new
{
	my ($class, $db, $conf) = @_;
	return bless {"db" => $db, "conf" => $conf}, $class;
}


#############################################################################
#	Sub
#		updatePassword
#
#	purpose
#		create a new salt, update user with new salt and new hashed password,
#		(optionally) unlock user account
#
#	arguments
#		(hashref) user, new password, [(boolean) unlock]
#
#	returns
#		result of DB update
#

sub updatePassword
{
	my ($this, $user, $pass) = @_;

	($user->{passwd}, $user->{salt}) = $this -> saltNewPassword($pass);

	# Write just these two columns. updateNode rewrites every column from the cached copy, so a
	# stale cached value (lasttime, say) would overwrite the database -- or, under a strict
	# sql_mode, fail the write and with it the login or reset.
	my $user_id = int($user->{user_id} || $user->{node_id} || 0);
	return 0 unless $user_id;
	my $db = $this->{db};
	my $updated = $db->sqlUpdate('user', { passwd => $user->{passwd}, salt => $user->{salt} }, "user_id=$user_id");
	return 0 unless $updated;
	if (ref($user->{type}) eq 'HASH' && $db->{cache}) {
		$db->{cache}->bumpVersionAndRecache($user);
	} else {
		$db->sqlInsert('version', { version_id => $user_id, version => 1 }, { -version => 'version + 1' });
	}
	return 1;
}

#############################################################################
#	Sub
#		saltNewPassword
#
#	purpose
#		create a new salt and use it to hash a given password
#
#	parameter
#		cleartext password
#
#	returns
#		array containing salt and hash
#

sub saltNewPassword
{
	my ($this, $pass) = @_;

	my $salt = $this->new_password_salt;
	my $pwhash = $this -> hashString($pass, $salt);
	return ($pwhash, $salt);
}

sub new_password_salt
{
	my ($this) = @_;

	my $shaPrefix = '$6$';
	my $saltLength = 20;

	my @base64 = ('A' .. 'Z', 'a' .. 'z', 0 .. 9, '.', '/');
	# 64 symbols divide 256 evenly, so masking each byte to 6 bits picks them uniformly.
	return $shaPrefix.join('', map { $base64[ ord($_) & 63 ] } split //, $this->random_bytes($saltLength));
}

# Where random_bytes reads from. Only tests change it (to prove it fails closed).
our $RANDOM_SOURCE = '/dev/urandom';

# $count bytes from the kernel's CSPRNG. Use this (not rand) for anything that has to be
# unguessable: salts, tokens, private file names. Dies rather than return fewer or weaker
# bytes; there is deliberately no fallback. t/227 checks the output's statistical quality.
sub random_bytes
{
	my ($this, $count) = @_;

	open(my $fh, '<:raw', $RANDOM_SOURCE) or die "random_bytes: cannot open $RANDOM_SOURCE: $!";
	my $got = read($fh, my $bytes, $count);
	close($fh);
	die "random_bytes: short read from $RANDOM_SOURCE\n" unless defined($got) && $got == $count;
	return $bytes;
}

# A random lowercase-hex string carrying $bytes bytes (default 16 = 128 bits).
sub random_hex
{
	my ($this, $bytes) = @_;
	return unpack('H*', $this->random_bytes($bytes || 16));
}

#############################################################################
# Password storage: user.passwd + user.salt.
#
#   hashed     salt "$6$...", passwd = hashString(password, salt). The normal form.
#   legacy     salt "$6$...", passwd = LEGACY_PASSWD_PREFIX . hashString(old stored value, salt):
#              a migrated pre-salt password. Those logins compared only the first 10
#              characters, so the first 10 typed characters (or all of them) are accepted, and a
#              successful login re-hashes the full password into the normal form.
#   none       NO_PASSWORD, empty or NULL: no usable password. Nothing authenticates against
#              it; a password reset still sets one. (A stand-in until "locked / no password"
#              is part of the user model.)
#   plaintext  no salt: pre-salt storage not yet migrated.
#
# Accounts awaiting activation store "token|expiry" with a real salt; they read as hashed and
# match no password, which is right.
#############################################################################

sub LEGACY_PASSWD_PREFIX { return 'legacy10:' }
sub NO_PASSWORD          { return '!no-password' }

sub password_kind
{
	my ($this, $user) = @_;
	my $passwd = $user->{passwd};
	return 'none' if !defined($passwd) || $passwd eq '' || $passwd eq NO_PASSWORD();
	return 'plaintext' unless defined($user->{salt}) && length($user->{salt});
	return 'legacy' if index($passwd, LEGACY_PASSWD_PREFIX()) == 0;
	return 'hashed';
}

# Does $cleartext (typed at login) match the user's stored password?
sub check_password
{
	my ($this, $user, $cleartext) = @_;
	return 0 unless defined($cleartext) && length($cleartext);

	my $kind = $this->password_kind($user);
	return 0 if $kind eq 'none';

	my ($passwd, $salt) = ($user->{passwd}, $user->{salt});
	my @candidates = (substr($cleartext, 0, 10), $cleartext);
	if ($kind eq 'plaintext')
	{
		return (grep { $_ eq $passwd } @candidates) ? 1 : 0;
	}
	if ($kind eq 'legacy')
	{
		return (grep { LEGACY_PASSWD_PREFIX() . $this->hashString($_, $salt) eq $passwd } @candidates) ? 1 : 0;
	}
	return $this->hashString($cleartext, $salt) eq $passwd ? 1 : 0;
}

# Does a login cookie ("title|<passwd column>", already split) authenticate this user?
sub check_password_cookie
{
	my ($this, $user, $cookie_pass, $raw_cookie) = @_;

	my $kind = $this->password_kind($user);
	return 0 if $kind eq 'none';
	return 1 if defined($cookie_pass) && length($cookie_pass) && $cookie_pass eq $user->{passwd};

	# Very old cookies carried title|crypt(plaintext, title). They predate passwords beyond
	# Latin-1, which crypt() can't take anyway.
	return 1 if $kind eq 'plaintext' && defined($raw_cookie) && $user->{passwd} !~ /[^\x00-\xFF]/
		&& $this->urlDecode($raw_cookie) eq $user->{title} . '|' . crypt($user->{passwd}, $user->{title});
	return 0;
}

# Stored in an older form that a login with the full password should replace?
sub password_needs_upgrade
{
	my ($this, $user) = @_;
	my $kind = $this->password_kind($user);
	return ($kind eq 'plaintext' || $kind eq 'legacy') ? 1 : 0;
}

# What a pre-salt (unsalted) account's (passwd, salt) become: a legacy hash of the stored
# password, or NO_PASSWORD when there is none. Returns an empty list for anything else.
# Always sets a salt, so nothing later mistakes the account for unmigrated.
sub migrated_legacy_password
{
	my ($this, $user) = @_;
	my $kind = $this->password_kind($user);
	my $unsalted = !(defined($user->{salt}) && length($user->{salt}));
	return unless $unsalted;

	my $salt = $this->new_password_salt;
	return (NO_PASSWORD(), $salt) if $kind eq 'none';
	return (LEGACY_PASSWD_PREFIX() . $this->hashString($user->{passwd}, $salt), $salt);
}

#############################################################################
#	Sub
#		hashString
#
#	Purpose
#		hash a password/string using a salt.
#
#	Parameters
#		cleartext password/string, salt
#
#	Returns
#		hashed password
#

sub hashString
{
	my ($this, $pass, $salt) = @_;

	# crypt() takes bytes: it downgrades characters up to U+00FF to single bytes and dies on
	# anything higher. Hash those strings as UTF-8 instead. Only strings that would die change,
	# so every existing hash still matches.
	if (defined($pass) && $pass =~ /[^\x00-\xFF]/)
	{
		utf8::encode($pass);
	}
	$pass = crypt($pass, $salt);
	# Salt prefix reveals algorithm, and we store the salt separately anyway
	$pass =~ s/^.*\$//;

	return $pass;
}

#############################################################################
#	Sub
#		getToken
#
#	Purpose
#		generate a token to activate a new account
#		or reset a lost password
#
#	Parameters
#		a user (NODE), password, action,
#		(optional) token expiry timestamp
#
#	Returns
#		a new token, or (boolean) passed check
#

sub getToken
{
	my ($this, $user, $pass, $action, $expiry) = @_;

	my $token = $this->hashString("$action$pass$expiry", $user -> {salt});
	# email clients may parse dots at end of links as outside link
	$token =~ s/\.+$//;
	return $token;
}

# The accounts with the SQL console (Everything::API::sqlprompt checks the same two names itself).
# Only they change each other's password, email address or name. Takes a user (blessed or hashref).
sub has_sql_console
{
	my ($this, $user) = @_;
	my $title = (blessed($user) ? $user->title : $user->{title}) // '';
	return $title =~ /\A(?:jaybonci|root)\z/i ? 1 : 0;
}

#############################################################################
#	Sub
#		getTokenLinkParameters
#
#	purpose
#		provide parameters for a link to allow a user to activate a new
#		account or reset their password
#
#	Parameters
#		(hashref) user, (string) what action the link is for,
#		password, (optional) expiry timestamp, (optional) page url
#

sub getTokenLinkParameters
{
	my ($this, $user, $pass, $action, $expiry) = @_;

	my $token = $this -> getToken($user, $pass, $action, $expiry);

	return {
		user => $$user{title} || $$user{nick}
		, token => $token
		, action => $action
		, expiry => $expiry
	};
}

#############################################################################
#	Sub
#		checkToken
#
#	purpose
#		check validity of token presented to activate or reset an account
#		and update account appropriately
#
#	parameter
#		(hashref) user, CGI object
#


sub checkToken
{
	# Explicit params (no longer reads $query) so both the legacy page flow and
	# the /api/users/confirm endpoint can call it. Returns 1 on success, 0 on
	# invalid/expired/mismatched token. #4335
	my ($this, $user, $action, $expiry, $passwd, $token) = @_;
	$_ //= '' foreach ($action, $expiry, $passwd, $token);

	# Every link carries its expiry, a ten-digit time, and is made from the account's salt.
	return 0 if $expiry !~ /\A[0-9]{10}\z/ || time() > $expiry;
	return 0 if !length($user->{salt} // '') || ref($passwd) || ref($token);
	return 0 if ($action ne 'activate' && $action ne 'reset')
		or $this->getToken($user, $passwd
			, $action, $expiry) ne $token;

	$this->updatePassword($user, $passwd);
	$this->securityLog($action eq 'activate' ? SECLOG_USER_SIGNUP : SECLOG_PASSWORD_RESET
		, $user, "$$user{title} account $action");
	return 1;
}

######################################################################
#	sub
#		cleanWordAggressive
#
#	Purpose
#		Rudimentarily trim plural, 'ed' suffixes from words.
#
#	Params
#		word	word to trim.
#
#	Returns
#		trimmed word.
#
#	Caveats
#		- This is a very simple trimmer, so some trimmings will
#         yield the incorrect new form of word (e.g. 'tied' becomes
#         'ty').  But most will be done correctly.
#       - This function could use a lot of improvement. Dropping
#         'ing' suffixes and improving replacement-suffix decision
#         making both would improve translation accuracy considerably.
#
#
######################################################################

sub cleanWordAggressive
{
	my ($this, $word) = @_;

	study $word;
	
	# trim trailing 'ed' suffixes
	$word =~ s/ssed$/ss/i;
	$word =~ s/ied$/y/i;
	$word =~ s/([cs])ed$/$1e/i;
	$word =~ s/([aeiou]{2}[^aeiou])ed$/$1/i;
	$word =~ s/([^aeiou]{2}[aeiou][^aeiou])ed$/$1/i;
	$word =~ s/([aeiou]{1}[^aeiou])ed$/$1e/i;
	$word =~ s/([^aeiou]{2})ed$/$1/i;
	
	# depluralize
	$word =~ s/(.{2,})ies$/$1y/i;
	$word =~ s/(.*[^eius])s$/$1/i;
	$word =~ s/sses$/ss/i;
	$word =~ s/([cs]h)es$/$1/i;
	$word =~ s/(.*)es$/$1e/i;

	# drop double chars at end of word, except for [lsaeiou]
	$word =~ s/([^lsaeiou])\1$/$1/;
	
	return $word;

}


#############################################################################
#	Sub
#		makeClean
#
#	Purpose
#       Takes a text string and removes HTML tags, drops all punctuation
#       embedded in words (except for '/' which is turned into its own
#       word), condenses whitespace, and returns the string.
#
#	Parameters
#       $text   The text string to process.
#
#	Returns
#		The cleaned string.
#
############################################################################
sub makeClean
{
    my ($this, $text) = @_;
    $text = lc($text);
	
    study $text;
    	
	# eliminate any HTML tags.
	$text =~ s/\<.*\>//g;
			
	# turn '/' into ' / '
	$text =~ s|/| / |g;

	# condense multiple whitespace.
	$text =~ s/\s{2,}/ /g;
	
	# drop trailing/leading whitespace.
	$text =~ s/^\s+//;
	$text =~ s/\s+$//;
	
	# eliminate all punctuation within letter/digit-containing words.
	$text =~ s/(\w)[^\w\s_]+/$1/g;
	$text =~ s/[^\w\s_]+(\w)/$1/g;

	return $text;
}

#############################################################################
#	Sub
#		makeCleanWords
#
#	Purpose
#       Cleans the string with makeClean, truncates each word to 20 chars,
#		and returns an array of the words in the text string.
#
#	Parameters
#       $text   The text string to process.
#		$harder	Aggressively clean each word with cleanWordAggressive,
#				if $this->{conf}->clean_search_words_aggressively is also set.
#
#	Returns
#		The array of words extracted from $text.
#
############################################################################
sub makeCleanWords
{
    my ($this, $text, $harder) = @_;
    $text = $this->makeClean($text);
	$harder &&= $this->{conf}->clean_search_words_aggressively;
	
	my @words = ();
	if ($text) {
		@words = map { substr($_, 0, 20) } split(/\s/, $text);
		
		if ($harder && @words)
		{
			@words = map { $this->cleanWordAggressive($_) }  @words;
		}
	}
	
	return @words;
}

#############################################################################
#	Sub
#		searchNodeName
#
#	Purpose
#		This is the node search function.  You give a search string
#		containing the words that you want, and this returns a list
#		of nodes (just the node table info, not the complete node).
#		The list is ordered such that the best matches come first.
#
#       Setting $useSoundex will do approximate matching using soundex
#       values rather than the actual words.  Matches with more
#       exact term matches will come first before the approximates.
#
#       Setting $matchAny will require only one search term to match;
#       if unset, all search terms must match.
#
#		The substring "typeis TYPE" in $searchWordswill restrict the search
#		by the given TYPE. Example: "everything typeis document"
#
#   Parameters
#       $searchWords    the search string to use to find node matches.
#       $TYPE           an array of nodetype IDs of the types that we want to
#                       restrict the search (useful for only returning
#                       results of a particular nodetype.
#       $useSoundex     1=use soundex values rather than words for matching.
#       $matchAny       1=match any single term, instead of all.
#
#	Returns
#		A sorted list of node hashes (just the node table info), in
#		order of best matches to worst matches. An additional key
#       'search_ranking' is added to each node hash, containing an integer
#       describing the 'reliability' of the match. Higher integers mean
#		better matches.
#
#	Package-global variables you should know about
#		$this->{conf}->clean_search_words_aggressively	1=try to trim plural, 'ed' suffixes from words
#		$this->{conf}->search_row_limit			maximum number of rows to return from a search.
#
#	Note
# 		If you get 'not found' on search queries which should return something,
# 		you probably need to increase tmp_table_size on the mysql server. Big
# 		GROUP BY queries require larger temporary tables.
#
#		We should probably take some measure to prevent nodes appearing which
#		are unreadable by the current user.
#
##############################################################################
sub searchNodeName {
	my ($this, $searchWords, $TYPE, $useSoundex, $matchAny) = @_;

	# clean the search words, aggressively if needed: once, as titles are when they are indexed
	my @prewords = $this->makeCleanWords($searchWords, 1);
	
	my ($typestr, $wherestr, $havingstr, $rankingstr) = ('') x 4;
	my %cooltypes = ();
	
	my $typePrefix = "n.type_nodetype IN (";
	$TYPE=[$TYPE] if (UNIVERSAL::isa($TYPE,'HASH'));

	if(ref($TYPE) eq 'ARRAY' and @$TYPE) {
		foreach(@$TYPE) {
			my $id = $this->{db}->getId($_);
			$cooltypes{$id} = 1 if defined $id;
		}
		my $first_id = $this->{db}->getId(shift @$TYPE);
		$typestr .= $typePrefix . $first_id if defined $first_id;
		$typePrefix = ", ";
		foreach(@$TYPE) {
			my $id = $this->{db}->getId($_);
			$typestr .= $typePrefix . $id if defined $id;
		}
	}
	
	my @words = ();
	my $typeis = 0;
	foreach (@prewords) {
		if ($typeis)
		{
			my $type = $this->{db}->getType($_);
			if ($type)
			{
				$typestr .= $typePrefix . $$type{node_id};
				$typePrefix = ", ";
			}
			$typeis = 0;
		}
		elsif ($_ eq "typeis")
		{
			$typeis = 1;	# next word is type spec
		}
		else
		{
			push(@words, $_) unless (exists $this->{conf}->nosearch_words->{$_} or length($_) < 2);
		}
	}
	
	$typestr .= ")" if ($typestr);

	if (not @words)
	{
    #No words should mean no search results
    return ();
	}
	else
	{
		$typestr = "AND $typestr" if ($typestr);
		
    	@words = map {$this->{db}->{dbh}->quote($_)} @words;

    	if ($useSoundex)
	    {
    	    $wherestr =
        		"sw.soundex_value in (LEFT(SOUNDEX(" .
				join("), 10), LEFT(SOUNDEX(", @words) .
				"), 10))";
    	}
    	else
    	{
        	$wherestr =
        		"sw.word IN (" .
	        	join(", ", @words) .
    	    	")";
	    }
		$wherestr = "($wherestr)";
		
		if ($matchAny or $useSoundex or (scalar @words > 1))
		{
			$rankingstr =
					"SUM((sw.word = " .
    				join(") + (sw.word = ", @words) .
    				"))";
  		
	  		if ($useSoundex)
  			{
  				$rankingstr =
  					"(2 * " . $rankingstr . ") + " .
  					"SUM((sw.soundex_value = LEFT(SOUNDEX(" .
	  				join("), 10)) + (sw.soundex_value = LEFT(SOUNDEX(", @words) .
  					"), 10)))";
  				# when using soundex, exact word matches get a weight of 2
  				# and soundex word matches get a weight of 1. Non-exact
  				# soundex matches get no weight.
	  		}
  		}
	  	else
  		{
	  		$rankingstr = '1';
  		}
    	
	    $havingstr = ($matchAny) ? '' : "HAVING COUNT(sw.node_id) = " . ($#words+1);
	}	
   	
   	my @ret = ();
	my $searchRowLimit = $this->{conf}->search_row_limit;

#    my $sql =
#    	"
#    	SELECT  $rankingstr AS search_ranking,
#                n.*
#        FROM    searchwords sw,
#                node n
#        WHERE   sw.node_id = n.node_id
#        AND     $wherestr
#        $typestr
#        GROUP   BY sw.node_id
#		$havingstr
#        ORDER   BY search_ranking DESC
#		LIMIT	$searchRowLimit
#        ";
#	$sql =~ s/\t/        /g; printLog $sql;
    my $sql =
    	"
    	SELECT  $rankingstr AS search_ranking, sw.node_id
        FROM    searchwords sw
        WHERE   $wherestr
        GROUP   BY sw.node_id
		$havingstr
        ORDER   BY search_ranking DESC
		LIMIT	$searchRowLimit
        ";

    my $rs = $this->{db}->{dbh}->prepare($sql) || die $!;
	
    $rs->execute;
	
    while(my $m = $rs->fetchrow_hashref)
    {
        #delete $$m{search_ranking};	# should we do this?
        my $N = $this->{db}->getNodeById($$m{node_id}, 'light');
		push @ret, $N if not @$TYPE or exists $cooltypes{$$N{type_nodetype}}; 
    }
    $rs->finish;
	
	return \@ret;
}

##########################################################################
#	Sub
#		insertSearchWord
#
#	Purpose
#		inserts a new node into the database -- for maintainence when 
#		new nodes are created
#
sub insertSearchWord {
	my ($this, $nodetitle, $node_id) = @_;

	my @words = $this->makeCleanWords($nodetitle, 1);
		   	
	if (@words) {
		my %wordhash = ();
			
		for (my $loop = 0; $loop <= $#words; $loop++) {
		    $wordhash{$words[$loop]} = $loop;
		}
		#were we using a larger text field, we would prob use the value
		#of this hash as a frequency entry.  But we're not.  Hurm...
			
		while (my ($word, $wpos) = each %wordhash) {
			$this->{db}->sqlInsert("searchwords", { 
				word => $word, 
				node_id => $node_id,
				# searchwords.soundex_value is char(10); SOUNDEX() runs longer for long words
				# (strict mode refuses the insert, non-strict cuts it), so store -- and compare,
				# in searchNodeName -- the first 10 characters.
				-soundex_value => "LEFT(SOUNDEX(".$this->{db}->{dbh}->quote($word)."), 10)" } 
			); 
		}
	}
	return 1;
}


############################################################################
#	Sub
#		removeSearchWord
#
#	Purpose
#		given a node(_id), remove it's entry from the searchword table 
#
sub removeSearchWord {
	my ($this, $NODE) = @_;

	return $this->{db}->sqlDelete("searchwords", "node_id=".$this->{db}->getId($NODE));
}



#############################################################################
#	Sub
#		regenSearchwords
#
#	Purpose
#		Wipe out and repopulate the contents of the searchwords table.
#		Maintenance function.
#
#   Parameters
#		none
#
#	Returns
#		none
#
#############################################################################
sub regenSearchwords
{
	my ($this) = @_;
	local $|=1;
	
	print "Regenerating searchwords, this could take a while...<br><br>\n";

	print 	"Will be cleaning words " .
			(($this->{conf}->clean_search_words_aggressively) ? "" : "non-") .
			"aggressively.<br>\n";
			
	print "Clearing searchwords table<br>\n ";
	$this->{db}->{dbh}->do("DELETE FROM searchwords");
 	
	print "Optimizing searchwords table<br>\n";
	$this->{db}->{dbh}->do("OPTIMIZE TABLE searchwords");

	print "Removing indexes from searchwords to speed upcoming inserts<br>\n";
	$this->{db}->{dbh}->do("  ALTER   TABLE searchwords
	            DROP    INDEX word,
	            DROP    INDEX soundex_value");

	print "Fetching node titles...<br>\n ";
	my $cursor = $this->{db}->{dbh}->prepare( "
		SELECT	title, node_id
		FROM	node
		");

	$cursor->execute || die $!;

	print "Inserting words from node titles into searchwords table...<br>\n ";

	my $insert = $this->{db}->{dbh}->prepare( "
		INSERT
		INTO	searchwords
		VALUES	(?, ?, SOUNDEX(?))
		"); # corresponding fields ought to be
		    # (word, node_id, soundex_value)
			# it's faster if we don't specify that in the INSERT though.
			
	my $nodecount = 0;
	my ($nodeid, $nodetitle, $word, $wpos) = (undef, undef, undef, undef);
	my @words = ();
	while (($nodetitle, $nodeid) = $cursor->fetchrow)
	{
		$nodecount++;
		if ($nodecount % 500 == 0) {
			print "$nodecount nodes...<br>\n ";
		}

		@words = $this->makeCleanWords($nodetitle, 1);
		   	
		if (@words) {
			my %wordhash = ();
			
			for (my $loop = 0; $loop <= $#words; $loop++)
			{
			    $wordhash{$words[$loop]} = $loop;
			}
			
			while (($word, $wpos) = each %wordhash)
			{
				$insert->execute($word, $nodeid, $word) || die $!;
			}
		}
	}
	$cursor->finish;
	
	print "Creating index (word) on searchwords table.<br>\n";
	$this->{db}->{dbh}->do("  ALTER   TABLE searchwords
	            ADD     INDEX word (word)
	        ") || die $!;

    print "Creating index (soundex_value) on searchwords table.<br>\n";
    $this->{db}->{dbh}->do("  ALTER   TABLE searchwords
                ADD     INDEX soundex_value (soundex_value)
            ") || die $!;

	print "<br><b>Done. $nodecount nodes processed.</b><br>\n ";
	return;
}

sub isEditor
{
	my ($this, $user, $nogods) = @_;
	return 0 if $this->isGuest($user);
	return $this->{db}->isApproved($user,$this->{db}->getNode('content editors','usergroup'), $nogods);
}

# Who may add things to categories (#4872). The one rule, used by the category API,
# Display Categories and the page data the Add to Category button and Categories
# nodelet read. It is the historical rule (opcode/category, htmlcode/categoryform):
# signed in, and Level 2 or a content editor.
sub can_add_to_categories
{
	my ($this, $user) = @_;
	return 0 if !$user || $this->isGuest($user);
	return 1 if $this->isEditor($user);
	return $this->getLevel($user) >= 2 ? 1 : 0;
}

# ...and to this category: editors anywhere; otherwise a public ("Any Noder")
# category, your own, or one run by a usergroup you are in. $user and $category are
# node hashrefs.
sub can_add_to_category
{
	my ($this, $user, $category) = @_;
	return 0 unless $category && $this->can_add_to_categories($user);
	return 1 if $this->isEditor($user);

	my $maintainer_id = $category->{author_user} || 0;
	return 1 if $maintainer_id == $Everything::CONF->guest_user;
	return 1 if $maintainer_id == $user->{node_id};

	my $maintainer = $this->{db}->getNodeById($maintainer_id);
	return 0 unless $maintainer && ($maintainer->{type}{title} // '') eq 'usergroup';
	return $this->inUsergroup($user, $maintainer, 'nogods') ? 1 : 0;
}

sub isDeveloper
{
	my ($this, $user, $nogods) = @_;
	return 0 if $this->isGuest($user);
	return $this->{db}->isApproved($user,$this->{db}->getNode('edev','usergroup'), $nogods);
}

sub isClientDeveloper
{
	my ($this, $user, $nogods) = @_;
	return 0 if $this->isGuest($user);
	return $this->{db}->isApproved($user,$this->{db}->getNode('clientdev','usergroup'), $nogods);
}

sub isAdmin
{
	my ($this, $user) = @_;
	return 0 if $this->isGuest($user);
	return $this->{db}->isGod($user);
}

# True if this viewer may see when the member was last here: always for the member themselves
# and for editors; for anyone else, unless the member has "Don't tell anyone when I was last here"
# (hidelastseen) set. Both arguments are node hashrefs or blessed nodes.
sub lasttime_visible_to
{
  my ($this, $member, $viewer) = @_;
  $member = $member->NODEDATA if blessed($member) && $member->can('NODEDATA');
  $viewer = $viewer->NODEDATA if blessed($viewer) && $viewer->can('NODEDATA');
  return 0 unless ref($member) eq 'HASH' && $member->{node_id};
  if (ref($viewer) eq 'HASH' && $viewer->{node_id} && !$this->isGuest($viewer)) {
    return 1 if $viewer->{node_id} == $member->{node_id};
    return 1 if $this->isEditor($viewer);
  }
  my $vars = $this->getVars($member) || {};
  return $vars->{hidelastseen} ? 0 : 1;
}

# Usergroups whose membership carries site-wide staff powers. Only admins change their
# membership or settings; editors and group owners manage every other usergroup. Shared
# by the usergroups API and the Simple Usergroup Editor page so the two can't drift.
my %ADMIN_MANAGED_USERGROUPS = map { $_ => 1 } ('gods', 'e2gods', 'content editors');

sub is_admin_managed_usergroup
{
	my ($this, $title) = @_;
	return $ADMIN_MANAGED_USERGROUPS{ lc( $title // '' ) } ? 1 : 0;
}

sub isChanop
{
	my ($this, $user, $nogods) = @_;
	return 0 if $this->isGuest($user);
	return $this->{db}->isApproved($user, $this->{db}->getNode('chanops','usergroup'),$nogods);
}

# Flush public chatter (the "clear the catbox" chanop/admin action). $user is a
# hashref. $scope:
#   'room' -> a chanop may clear ONLY their current room's public chatter
#   'all'  -> an admin may clear ALL public chatter, in every room
# Returns { success => 1, deleted => N, scope => ... } on success, or
# { success => 0, forbidden => 1, error => ... } when the user lacks the role.
# Writes a SECLOG_CATBOX_FLUSH audit entry on success. Backs the unified
# Everything::API::chatter `clear` endpoint; replaces the orphaned flushcbox opcode.
sub flushChatter
{
	my ($this, $user, $scope) = @_;
	$scope = (defined $scope && $scope eq 'all') ? 'all' : 'room';

	if($scope eq 'all')
	{
		return { success => 0, forbidden => 1, error => 'Administrator access required' }
			unless $this->isAdmin($user);
		my $deleted = $this->{db}->sqlDelete('message', 'for_user=0');
		$this->securityLog(SECLOG_CATBOX_FLUSH, $user, 'All public chat flushed.');
		return { success => 1, deleted => int($deleted), scope => 'all' };
	}

	# room scope -- chanops (and gods, since isChanop includes them) only
	return { success => 0, forbidden => 1, error => 'Chanop access required' }
		unless $this->isChanop($user);

	my $room = int($user->{in_room});
	my $room_node = $room ? $this->{db}->getNodeById($room) : undef;
	my $where = $room_node ? "room '$room_node->{title}'"
	          : ($room ? "expired room (#$room)" : 'outside');
	my $deleted = $this->{db}->sqlDelete('message', "for_user=0 AND room=$room");
	$this->securityLog(SECLOG_CATBOX_FLUSH, $user, "Chat $where flushed.");
	return { success => 1, deleted => int($deleted), scope => 'room', room => $room };
}

# The writeuptypes that may only be *set* by Content Editors (or the two
# dictionary-import bot accounts). 'definition' is reserved for Webster 1913
# style entries; 'lede' was meant to head an e2node. Historically the legacy
# maintenance.pm form-handler enforced this by silently downgrading any
# disallowed choice to 'thing' on every edit -- which is exactly what produced
# the #3396 "my definition reverts to thing whenever I fix a typo" bug. We do
# NOT clobber: see can_set_writeuptype below.
sub restricted_writeuptypes
{
	return { 'definition' => 1, 'lede' => 1 };
}

# Decide whether a user is allowed to set a writeup to a given writeuptype.
#
# Pure-data on purpose (no blessed/hashref node juggling): callers pass
# primitives so this is identical from the blessed API-controller world and the
# raw-hashref publish path.
#
#   is_editor    => bool   ($user->is_editor in controllers)
#   username     => string ($user->title)
#   new_type     => string the writeuptype title being set (e.g. 'lede')
#   current_type => string|undef the writeup's existing writeuptype title, or
#                   undef for a brand-new publish (nothing to grandfather)
#
# Rule: anyone may set a non-restricted type. Restricted types ('definition',
# 'lede') may be set by editors and the Webster 1913 / Virgil bots. A
# non-editor may also *keep* a restricted type the writeup already has
# (new_type eq current_type) -- some users hold ledes from before the rule, and
# editing the body must not force a type change or block the save. They simply
# cannot switch *to* a restricted type or move between the two.
sub can_set_writeuptype
{
	my ($this, $opts) = @_;

	my $new = lc($opts->{new_type} // '');
	return 1 unless $this->restricted_writeuptypes->{$new};

	return 1 if $opts->{is_editor};

	my $username = $opts->{username} // '';
	return 1 if $username eq 'Webster 1913' or $username eq 'Virgil';

	return 1 if defined($opts->{current_type})
		and lc($opts->{current_type}) eq $new;

	return 0;
}

#TODO: Work on me some, not sure how I'm going to use this
sub chatSigils
{
	my ($this, $user, $exclude, $nolinks) = @_;
	
	my $sigils = "";
	$sigils .= '@' if $this->isAdmin($user) and not $this->getParameter($user,"hide_chatterbox_staff_symbol");
	$sigils .= '$' if not $this->isAdmin($user) and $this->isEditor($user, "nogods") and not $this->getParameter($user,"hide_chatterbox_staff_symbol");
	$sigils .= '+' if $this->isChanop($user, "nogods") and not $this->getParameter($user,"hide_chatterbox_staff_symbol");
	$sigils .= '%' if $this->isDeveloper($user, "nogods");

	return $sigils;
}

sub getLevel {
	my ($this, $user) = @_;
	$this->{db}->getRef($user);
	return $$user{level} if $$user{level};
	return 0 if $this->isGuest($user);

	my $level_override = $this->{db}->getNodeParam($user, "level_override");
	return $level_override if $level_override;

	my $exp = $$user{experience};
	my $V = Everything::getVars($user);
        my $numwriteups = $$V{numwriteups};

        my $EXP = Everything::getVars($this->{db}->getNode('level experience','setting'));
	my $WRP = Everything::getVars($this->{db}->getNode('level writeups', 'setting'));

	my $maxlevel = 1;
	while (exists $$EXP{$maxlevel}) { $maxlevel++ }

	$exp ||= 0;
	$numwriteups ||= 0;
        my $level = 0;
        for (my $i = 1; $i < $maxlevel; $i++) {
                if ($exp >= $$EXP{$i} and $numwriteups >= $$WRP{$i}) {
                        $level = $i;
                }
        }

        return $level;
}

sub getLevelTitle {
	my ($this, $lvl) = @_;
	$lvl ||= 0;
	my $titles = Everything::getVars($this->{db}->getNode("level titles","setting"));
	return $titles->{$lvl};
}

########################################################################
#

sub userCanCloak
{
  my ($this, $user) = @_;
  $this->{db}->getRef($user);
  return ($this->getLevel($user) >= 10 or $this->isEditor($user) or $this->{db}->getNodeParam($user, "cancloak")) || "0";
}

sub setParameter
{
  my ($this, $node, $user, $param, $paramvalue) = @_;
  
  return unless defined($node);
  return unless defined($user);
  return unless defined($param);

  if(ref $node eq "")
  {
    $node = $this->{db}->getNodeById($node);
  }

  return unless $node;
  my $paramdata = $this->getParameterForType($node->{type}, $param);  
  
  return if !$this->canSetParameter($node,$user,$param);

  if(exists($paramdata->{validate}))
  {
    return if not exists($Everything::Application::PARAMVALIDATE->{$paramdata->{validate}});
    return if not $Everything::Application::PARAMVALIDATE->{$paramdata->{validate}}->($this, $node, $user, $paramvalue);
  }
  
  $this->{db}->setNodeParam($node, $param, $paramvalue);

  # seclog: PARAMETER_CHANGE event, with the affected node as the subject (#4272 -- no
  # longer needs the 'parameter' opcode node to exist).
  $this->securityLog(SECLOG_PARAMETER_CHANGE, $user, "Set parameter '$param' as '$paramvalue' on '$$node{title}'", $node);
  return 1;
}

sub delParameter
{
  my ($this, $node, $user, $param) = @_;
  
  return unless defined($node);
  return unless defined($user);
  return unless defined($param);

  if(ref $node eq "")
  {
    $node = $this->{db}->getNodeById($node);
  }

  return unless $node;
  return if !$this->canSetParameter($node,$user,$param);
  $this->{db}->deleteNodeParam($node, $param);

  # seclog: PARAMETER_CHANGE event, with the affected node as the subject (#4272 -- no
  # longer needs the 'parameter' opcode node to exist).
  $this->securityLog(SECLOG_PARAMETER_CHANGE, $user, "Deleted parameter '$param' from '$$node{title}'", $node);
  return 1; 
}

sub getParameter
{
  my ($this, $node, $param) = @_;
  return unless defined($node);
  return unless defined($param);

  # Avoid getNode for speed. This is important
  return $this->{db}->getNodeParam($node, $param);
}

sub canSetParameter
{
  my ($this, $node, $user, $param) = @_;

  $this->{db}->getRef($node);
  return unless $node;
  my $paramdata = $this->getParameterForType($node->{type}, $param);  
  if(not defined($paramdata))
  {
    return;
  }
  my $can_assign = 0;
  foreach my $assignable (@{$paramdata->{assignable}})
  {
    if(not exists($Everything::Application::PARAMVALIDATE->{$assignable}))
    {
      return;
    }

    $can_assign = $Everything::Application::PARAMVALIDATE->{$assignable}->($this, $node, $user, undef);
    last if $can_assign;
  }
  return $can_assign;

}

sub getParametersForType
{
  my ($this, $type) = @_;
  if(ref $type eq "")
  {
    if($type =~ /^\d+$/)
    {
      $this->{db}->getRef($type);
    }else{
      $type = $this->{db}->getType($type);
    }
  }
  return unless $type;

  my $paramsbytype = $Everything::Application::PARAMSBYTYPE->{$type->{title}};
  @{$paramsbytype}{keys %{$Everything::Application::PARAMSBYTYPE->{_ALLTYPES}}} = values %{$Everything::Application::PARAMSBYTYPE->{_ALLTYPES}};
  return $paramsbytype;
}

sub getParameterForType
{
  my ($this, $type, $param) = @_;
  return unless defined($param);
  my $all_params_for_type = $this->getParametersForType($type);
  return $all_params_for_type->{$param};
}

sub getNodesWithParameter
{
  my ($this, $param, $value) = @_;
  return unless exists($PARAMS->{$param});
  return $this->{db}->getNodesWithParam($param, $value);
}

sub securityLog
{
  # $event is a SECLOG_* event id (0..65535) from Everything::SecurityLog. $subject is
  # an optional affected node (reparent target, XP recipient, ...). undef event -> no log.
  # See docs/seclog-decoupling-design.md.
  my ($this, $event, $user, $details, $subject) = @_;
  my $db = $this->{db};

  return unless defined $event;                         # nothing to log
  my $event_id = $event;

  if(defined($user) and $user eq "-1")
  {
    $user = $db->getNode("root","user");
  }else{
    $db->getRef($user);
  }
  return unless defined($user);

  my $subject_id;
  if (defined $subject)
  {
    $db->getRef($subject);
    $subject_id = ref $subject ? $subject->{node_id} : $subject;
  }

  # seclog_details is char(255); a longer value would fail the insert and lose the entry.
  $details = substr($details, 0, 255) if defined $details && length($details) > 255;

  return $db->sqlInsert('seclog', {
    'seclog_event'   => $event_id,
    'seclog_subject' => $subject_id,
    'seclog_user'    => $$user{node_id},
    'seclog_details' => $details,
  });
}

# A failed password sign-in, written to the security log (Security Monitor: "Failed
# sign-ins"). $account is the account someone tried (hashref), or undef when no account
# has that name. The attempted name is never stored: people type their password into the
# username field by mistake. Recorded as Guest User, since nobody is signed in.
sub record_failed_signin
{
  my ($this, $account, $ip) = @_;
  my $details = ($ip || 'unknown address') . ($account ? '' : ' (no such account)');
  my $ok = eval { $this->securityLog(SECLOG_FAILED_SIGNIN, $this->{conf}->guest_user, $details, $account); 1 };
  $this->devLog("record_failed_signin: $@") unless $ok;    # never let this break signing in
  return $ok;
}

# Security-monitor read side (#4272 phase 4). Both key off seclog_event via the
# Everything::SecurityLog enum -- no node lookups -- so they survive node deletion.

# Returns an arrayref of { event_id, key, name, group, count } for every event in
# the registry, counts pulled from a single grouped query over seclog_event.
sub seclog_event_counts
{
  my ($this) = @_;
  my %count;
  my $csr = $this->{db}->sqlSelectMany( 'seclog_event, COUNT(*) AS n', 'seclog',
    '1=1', 'GROUP BY seclog_event' );
  if ($csr) {
    while ( my $r = $csr->fetchrow_hashref ) { $count{ $r->{seclog_event} } = $r->{n}; }
    $csr->finish;
  }
  my @out;
  for my $ev ( Everything::SecurityLog->all ) {
    push @out, {
      event_id => int( $ev->{id} ),
      key      => $ev->{key},
      name     => $ev->{desc},
      group    => $ev->{group},
      count    => int( $count{ $ev->{id} } || 0 ),
    };
  }
  return \@out;
}

# Returns { entries => [...], total => N } for one event id, newest first.
# Each entry's linked node is the seclog_subject (the affected node), not the
# old category node.
sub seclog_entries
{
  my ( $this, $event_id, $startat, $limit ) = @_;
  my $db = $this->{db};
  $event_id = int( $event_id || 0 );
  $startat  = int( $startat  || 0 );
  $limit    = int( $limit    || 50 );

  my $total = $db->sqlSelect( 'COUNT(*)', 'seclog', "seclog_event = $event_id" ) || 0;
  my $csr = $db->sqlSelectMany( '*', 'seclog',
    "seclog_event = $event_id ORDER BY seclog_time DESC", "LIMIT $startat, $limit" );

  my @entries;
  if ($csr) {
    while ( my $row = $csr->fetchrow_hashref ) {
      my $subj = $row->{seclog_subject}
        ? $db->getNodeById( $row->{seclog_subject}, 'light' ) : undef;
      my $user = $db->getNodeById( $row->{seclog_user}, 'light' );
      push @entries, {
        subject_id    => $subj ? int( $subj->{node_id} ) : 0,
        subject_title => $subj ? $subj->{title} : undef,
        user_id       => $user ? int( $user->{node_id} ) : 0,
        user_title    => $user ? $user->{title} : 'Unknown',
        time          => $row->{seclog_time},
        details       => $row->{seclog_details} || '',
      };
    }
    $csr->finish;
  }
  return { entries => \@entries, total => int($total) };
}

# -------------------------------------------------------------------------
# nodenote_is_lifecycle($notetext) -- true when a node note is an
# auto-generated lifecycle breadcrumb (publish / unpublish / remove / insure /
# create / review-request) rather than a human-written editorial note. These
# are attributed to the acting user, so the "noter_user != 0" system filter
# does not catch them. Keep @NODENOTE_LIFECYCLE_RE in sync with the
# addNodeNote/add_nodenote call sites in API::drafts, API::admin, this module
# ("Removed by"), and Delegation::maintenance. nodenote_editorial_sql() is the
# SQL companion for paged queries where count()/LIMIT must agree.
# -------------------------------------------------------------------------
our @NODENOTE_LIFECYCLE_RE = (
  qr/^Published from draft$/,
  qr/^Republished writeup by /,
  qr/^Returned to drafts\b/,
  qr/^Removed(?::| by)/,
  qr/^(?:Un)?[Ii]nsured$/,
  qr/^Created by /,
  qr/requested review\b/,
);

sub nodenote_is_lifecycle
{
  my ($this, $notetext) = @_;
  return 0 unless defined $notetext;
  for my $re (@NODENOTE_LIFECYCLE_RE) {
    return 1 if $notetext =~ $re;
  }
  return 0;
}

# SQL WHERE fragment keeping ONLY editorial notes (excludes the lifecycle
# breadcrumbs above). Mirror @NODENOTE_LIFECYCLE_RE when either changes.
sub nodenote_editorial_sql
{
  my ($this) = @_;
  my $re = '^Published from draft$'
    . '|^Republished writeup by '
    . '|^Returned to drafts'
    . '|^Removed(:| by)'
    . '|^(Un)?[Ii]nsured$'
    . '|^Created by '
    . '|requested review';
  return "notetext NOT REGEXP " . $this->{db}->quote($re);
}

sub addNodeNote
{
  my ($this, $node, $notetext, $user) = @_;

  # Extract node_id - handle both hashrefs and blessed objects
  my $node_id;
  if (ref($node))
  {
    # Check if it's a blessed object with node_id method
    if (blessed($node) && $node->can('node_id'))
    {
      $node_id = $node->node_id;
    }
    else
    {
      # Regular hashref
      $this->{db}->getRef($node);
      $node_id = $node->{node_id};
    }
  }
  else
  {
    $node_id = $node;
  }

  my $user_id = 0;

  if ($user)
  {
    # Extract user_id - handle both hashrefs and blessed objects
    # Note: We only store the user_id in noter_user field.
    # The display layer (getNodeNotes) looks up the username for display.
    # Do NOT prepend user attribution to notetext - that causes duplication.
    if (ref($user))
    {
      if (blessed($user) && $user->can('node_id'))
      {
        $user_id = $user->node_id;
      }
      else
      {
        $this->{db}->getRef($user);
        $user_id = $user->{node_id};
      }
    }
    else
    {
      $user_id = $user;
    }
  }

  $this->{db}->sqlInsert("nodenote", {
    nodenote_nodeid => $node_id,
    noter_user => $user_id,
    notetext => $notetext
  });

  # Note: Omitting addNotification for now as it requires htmlcode delegation
  # which is not available in Application context
  return;
}

sub isGuest
{
  my ($this, $user) = @_;
  return unless defined $user;
  my $userid = undef;
  if(ref $user eq "")
  {
    $userid = $user;
  }elsif(blessed($user) && $user->isa('Everything::Node')){
    # A blessed Everything::Node is hashref-based but has no {node_id} key (its hash holds Moose
    # attributes), so resolve the id through the object. Limited to Everything::Node so a blessed
    # non-node hashref that does carry {node_id} keeps the hashref path below.
    $userid = $user->node_id;
  }else{
    $userid = $user->{node_id};
  }

  return 0 unless defined $userid;
  return ($this->{conf}->guest_user == $userid);
}

sub metaDescription
{
  my ($this, $node) = @_;

  my $writeuptext = undef;
  if($node->{type}->{title} eq "writeup")
  {
    $writeuptext = $node->{doctext};
  }elsif($node->{type}->{title} eq "e2node")
  {
    my $WUs = undef;
    my $lede = $this->{db}->getNode("lede","writeuptype");
    foreach my $writeup(@{$node->{group}})
    {
      my $thisWU = $this->{db}->getNodeById($writeup);
      if(($thisWU->{wrtype_writeuptype} // 0) == $lede->{node_id})
      {
        $writeuptext = $thisWU->{doctext};
	last;
      }
      push @$WUs,$thisWU;
    }
    if($WUs and not defined($writeuptext))
    {
      $WUs = [sort {$b->{reputation} <=> $a->{reputation}} @$WUs];
      $writeuptext = $WUs->[0]->{doctext};
    }
  }
  if($writeuptext)
  {
    study($writeuptext);
    # Process E2 soft links: [target|display text] -> display text
    $writeuptext =~ s/\[[^\[\]\|]+\|([^\[\]]+)\]/$1/g;
    # Remove remaining simple links: [link] -> link
    $writeuptext =~ s/\[([^\[\]]+)\]/$1/g;
    # Strip HTML tags
    $writeuptext =~ s/\<.*?\>//g;
    # Collapse whitespace
    $writeuptext =~ s/\s+/ /g;
    $writeuptext = $this->encodeHTML($writeuptext);

    # Truncate to 155 characters at word boundary
    if (length($writeuptext) > 155) {
      $writeuptext = substr($writeuptext, 0, 155);
      # Truncate at last space to avoid cutting mid-word
      $writeuptext =~ s/\s+\S*$//;
      $writeuptext .= '...';
    }
  }else{
    $writeuptext = "Everything2 is a community for fiction, nonfiction, poetry, reviews, and more. Get writing help or enjoy nearly a half million pieces of original writing.";
  } 
  return qq|<meta name="description" content="$writeuptext">|;
}


#############################################################################
#	Sub
#		encodeHTML
#
#	Purpose
#		Convert the HTML markup characters (>, <, ", etc...) into encoded
#		characters (&gt;, &lt;, &quot;, etc...).  This causes the HTML to be
#		displayed as raw text in the browser.  This is useful for debugging
#		and displaying the HTML.
#
#	Parameters
#		$html - the HTML text that needs to be encoded.
#		$adv - Advanced encoding.  Pass 1 if some non-HTML, but Everything
#			specific characters should be encoded.
#
#	Returns
#		The encoded string
#
sub encodeHTML
{
	my ($this, $html, $adv) = @_;

	# Moved from Everything::HTML;
	# Formerly the '&amp;' *had* to be done first.  Otherwise, it would convert
	# the '&' of the other encodings. However, it is now designed not to encode &s that are part of entities.
        #$html =~ s/&(?!\#(?>x[0-9a-fA-F]+|[0-9]+);)/&amp;/g;

	$html ||= "";
	$html =~ s/\&/\&amp\;/g;
	$html =~ s/\</\&lt\;/g;
	$html =~ s/\>/\&gt\;/g;
	$html =~ s/\"/\&quot\;/g;

	if($adv)
	{
		$html =~ s/\[/\&\#91\;/g;
		$html =~ s/\]/\&\#93\;/g;
	}

	return $html;
}

sub isSpider
{
	my ($this) = @_;

	# Check AWS WAF Bot Control header (set by CloudFront WAF)
	# This is the authoritative source - AWS maintains bot detection
	my $waf_bot_detected = $ENV{HTTP_X_AMZN_WAF_BOT_DETECTED};
	if (defined $waf_bot_detected) {
		return $waf_bot_detected eq 'true' ? 1 : 0;
	}

	# No WAF header means local dev or direct ALB access - assume not a spider
	return 0;
}

sub inDevEnvironment
{
	my ($this) = @_;
	return $this->{conf}->environment eq "development";
}

sub node2mail {
	my ($this, $addr, $node, $html) = @_;

	# Skip sending email in development - no AWS SES access
	if ($this->inDevEnvironment) {
		my $subject = $$node{title} // '(no subject)';
		my $to = ref $addr eq "ARRAY" ? join(", ", @$addr) : ($addr // '(no address)');
		$this->devLog("node2mail: Skipping email in development. Subject: $subject, To: $to");
		$this->dev_mail_spool($addr, $subject, $$node{doctext});
		return "dev-skipped";
	}

	my @addresses = (ref $addr eq "ARRAY") ? @$addr:($addr);
	my ($user) = $this->{db}->getNodeWhere({node_id => $$node{author_user}},$this->{db}->getType("user"));
	my $subject = $$node{title};
	my $body = $$node{doctext};

	my $from = $this->{conf}->mail_from;

	# Suppress DIE handler for Paws calls - internal eval errors shouldn't trigger global handler
	local $SIG{__DIE__} = sub { };

	my $email = eval { Paws->service('SES', region => $this->{conf}->current_region) };
	return unless $email;

	my $response = eval {
		$email->SendEmail(
			'Destination' => {
				'ToAddresses' => \@addresses,
			},
			'Message' => {
				'Body' => {
					'Html' => {
						'Charset' => 'UTF-8',
						'Data' => $body,
					},
				},
				'Subject' => {
					'Charset' => 'UTF-8',
					'Data' => $subject
				}
			},
			'Source' => $from
		)
	};
	return unless $response;
	return $response->MessageId;
}

# A mail node ready for node2mail: a copy of the named mail template with its placeholders
# filled from $values (e.g. { name => ..., link => ..., servername => ... }). Templates write
# a placeholder as «key», &#171;key&#187;, <key> or &lt;key&gt;; every form is filled.
# Always a copy: the template is a cached node shared by every later request on the worker,
# so filling it in place would send one person's link to the next.
sub mail_from_template
{
	my ($this, $title, $values) = @_;

	my $template = $this->{db}->getNode($title, 'mail') or return;
	my %mail = %$template;
	my $text = $mail{doctext} // '';
	foreach my $key (keys %{ $values || {} })
	{
		my $value = $values->{$key} // '';
		$text =~ s/(?:\x{AB}|&#171;|&lt;|<)\Q$key\E(?:\x{BB}|&#187;|&gt;|>)/$value/g;
	}
	$mail{doctext} = $text;
	return \%mail;
}

# Development only: keep a copy of each email node2mail would have sent, one JSON file per
# message, so the mail itself (password reset and activation links especially) can be read
# back and followed: tools/test-password-reset.pl --sent, and the e2e specs through it.
our $DEV_MAIL_SPOOL = '/tmp/e2-dev-mail';
my $dev_mail_seq = 0;

sub dev_mail_spool
{
	my ($this, $addr, $subject, $body) = @_;
	return unless $this->inDevEnvironment;

	my @to = ref $addr eq 'ARRAY' ? @$addr : ($addr);
	my $ok = eval {
		mkdir $DEV_MAIL_SPOOL unless -d $DEV_MAIL_SPOOL;
		my $file = sprintf('%s/%d.%06d-%d-%d.json', $DEV_MAIL_SPOOL, Time::HiRes::gettimeofday(), $$, ++$dev_mail_seq);
		open(my $fh, '>:raw', $file) or die "open $file: $!";
		print $fh JSON::encode_json({ to => [ map { $_ // '' } @to ], subject => $subject // '', body => $body // '', sent => time() });
		close($fh);
		1;
	};
	$this->devLog("node2mail: could not spool development mail: $@") unless $ok;
	return $ok;
}

# Replaces the htmlcode of the same name
# Tested in 002
sub convertDateToEpoch
{
  my ($this, $date) = @_;

  my ($d, $t) = split(' ', $date);
  my ($year,$month,$day) = split('-',$d);

  # In the QA environment, lots of dates are 0
  if($year eq "0000")
  {
    return 0;
  }
  my ($hour,$min,$sec) = split(':', $t);
  # timegm() (UTC) replaces Date::Calc::Date_to_Time -- the app is UTC-everywhere
  # (Apache TZ='+0000', container TZ=Etc/UTC), so this is behaviour-preserving and
  # TZ-independent, and it drops the Date::Calc -> Bit::Vector dep (which doesn't
  # build under gcc-15/C23 on Ubuntu 26.04). Note timegm month is 0-based.
  my $epoch = timegm($sec, $min, $hour, $day, $month - 1, $year);
  return $epoch;
}

sub convertEpochToDate
{
  my ($this, $epoch) = @_;
  # Normally gmtime would be appropriate, but in production we use gmtime as localtime
  # In dev, gmtime breaks things

  my $timedata = [localtime($epoch)];
  return join(" ", join("-",$timedata->[5]+1900,sprintf("%02d",$timedata->[4]+1),sprintf("%02d",$timedata->[3])),join(":",sprintf("%02d", $timedata->[2]),sprintf("%02d",$timedata->[1]),sprintf("%02d", $timedata->[0])));
}

=head2 inHalloweenPeriod

Check if we're currently in the Halloween period when costumes should display.
The Halloween period runs from October 25 through November 2.

Can be forced on via Configuration->force_halloween_mode for testing.

Returns: 1 if in Halloween period, 0 otherwise

=cut

sub inHalloweenPeriod
{
  my ($this) = @_;

  # Check config flag for testing override
  return 1 if $Everything::CONF->force_halloween_mode;

  my ($sec, $min, $hour, $mday, $mon, $year) = localtime(time);
  $mon++;  # localtime returns 0-11, we need 1-12

  # Halloween period: October 25 - November 2
  return 1 if ($mon == 10 && $mday >= 25);  # Oct 25-31
  return 1 if ($mon == 11 && $mday <= 2);   # Nov 1-2
  return 0;
}

=head2 costume_name($user, $vars)

The costume a user is wearing, to show in place of their name (Other Users, the
chatterbox, the message ticker), or '' outside the Halloween period or if they
have none. Their links still go to the real user. Pass $vars if you already
have the user's settings.

=cut

sub costume_name
{
  my ($this, $user, $vars) = @_;
  return '' unless $user && $this->inHalloweenPeriod();

  $vars ||= $this->getVars($user) || {};
  my $costume = $vars->{costume} // '';
  $costume =~ s/\t//g;
  return $costume =~ /\S/ ? $costume : '';
}

# used as a part of the sendPrivateMessage htmlcode refactor, possibly other places
# Tested in 003
sub messageCleanWhitespace
{
	my ($this, $message) = @_;

	#ensure message doesn't have any embeded newlines, which cause headaches
	$message =~ s/\n/ /g; #Strip newlines
	if($message =~ /^\s*(.*?)$/) { $message=$1; } # Strip starts with spaces
	if($message =~ /^(.*?)\s*$/) { $message=$1; } # Strip ends with spaces
	$message =~ s/\s+/ /g;	#only need 1 space between things	
	return $message;
}

# used as a part of the sendPrivateMessage htmlcode refactor
sub isUsergroup
{
	my ($this, $usergroup) = @_;
	return $usergroup->{type}->{title} eq "usergroup";	
}

sub isUser
{
	my ($this, $user) = @_;
	return $user->{type}->{title} eq "user";
}

sub isUserOrUsergroup
{
	my ($this, $user_or_usergroup) = @_;
	return ($this->isUser($user_or_usergroup) or $this->isUsergroup($user_or_usergroup));
}

sub inUsergroup
{
	my ($this, $user, $usergroup, $nogods) = @_;
	if(ref $usergroup eq "")
	{
		$usergroup = $this->{db}->getNode($usergroup, "usergroup");
	}
  return 0 unless $usergroup;
	return $this->{db}->isApproved($user,$usergroup,$nogods);
}

sub userIgnoresMessagesFrom
{
	my ($this, $user, $nodefrom) = @_;
	my $user_id = $user;
	if(ref $user ne "")
	{
		$user_id = $user->{node_id};
	}
	
	my $nodefrom_id = $nodefrom;
	if(ref $nodefrom ne "")
	{
		$nodefrom_id = $nodefrom->{node_id};
	}

	my $result = $this->{db}->sqlSelect("messageignore_id","messageignore","messageignore_id=".$this->{db}->quote($user_id)." and ignore_node=".$this->{db}->quote($nodefrom_id));
	return $result;
}

sub isUnvotable
{
	my ($this, $node) = @_;
	
	if(ref $node eq "")
	{
		$node = $this->{db}->getNodeById($node);
	}

	return unless $node;
	return unless $node->{type}->{title} eq "e2node" or $node->{type}->{title} eq "writeup";

	if($node->{type}->{title} eq "writeup")
	{
		if($this->getParameter($node, "prevent_vote") )
		{
			return 1;
		}else{
			return $this->isUnvotable($node->{parent_e2node});
		}
	}else{
		return $this->getParameter($node, "prevent_vote");
	}
}

# A writeup nobody may vote on: a Webster 1913 definition, or one marked
# prevent_vote (on the writeup or its e2node). Takes an id, a hashref or a
# blessed node.
sub writeupIsUnvotable
{
	my ($this, $writeup) = @_;

	$writeup = $writeup->NODEDATA if blessed($writeup) && $writeup->isa('Everything::Node');
	$writeup = $this->{db}->getNodeById($writeup) if ref $writeup eq '';
	return 0 unless $writeup && $writeup->{type}{title} eq 'writeup';

	my $definition = $this->{db}->getNode('definition', 'writeuptype');
	return 1 if $definition && ($writeup->{wrtype_writeuptype} || 0) == $definition->{node_id};

	return $this->isUnvotable($writeup) ? 1 : 0;
}

sub isMaintenanceNode
{
	my ($this, $node) = @_;

	if(ref $node eq "")
	{
		$node = $this->{db}->getNodeById($node);
	}

	return unless $node and $node->{node_id};
	return unless defined $node->{type}->{title}
		and ($node->{type}->{title} eq "e2node" or $node->{type}->{title} eq "writeup");

	my $maintenance_nodes = [@{$this->{conf}->maintenance_nodes}];

	if($node->{type}->{title} eq "writeup")
	{
		if(grep {$_ == $node->{node_id}} @$maintenance_nodes)
		{
			return 1;
		}else{
			return $this->isMaintenanceNode($node->{parent_e2node});
		}
	}else{
		return (grep {$_ == $node->{node_id}} @$maintenance_nodes);
	}
}

sub getMaintenanceNodesForUser
{
	my ($this, $user) = @_;

	my $uid = $user;
	if(ref $user ne "")
	{
		$uid = $user->{node_id};
	}

	my $maint_nodes = undef;
	foreach my $val (@{$this->{conf}->maintenance_nodes})
	{
		my $node = $this->{db}->getNodeById($val);
		next unless $$node{'group'};

		my $wu_ids = $$node{'group'};

		my $numwus = scalar @$wu_ids;
		foreach my $wu_id (@$wu_ids) {
			my $wu = $this->{db}->getNodeById($wu_id);
			$maint_nodes->{$wu_id} = 1 if defined($wu->{author_user}) and $uid == $$wu{'author_user'};
		}
	}

	return [keys %$maint_nodes];
}

sub canSeeDraft
{
	my ($this, $user, $draft, $disposition) = @_;

	# disposition can either be "edit" or "find"
	$disposition ||= "";

	return 0 if $this->isGuest($user);

	# Take a node hashref, a blessed Everything::Node (its row is under NODEDATA; a blessed user
	# was refused every draft, #4765) or a node id.
	for my $n ($user, $draft)
	{
		$n = $n->NODEDATA if blessed($n) && $n->isa('Everything::Node');
		$n = $this->{db}->getNodeById($n) if defined $n && ref $n eq "";
	}

	# getNodeById leaves the -1 superuser sentinel (and an unknown id) as a non-node
	return 0 unless UNIVERSAL::isa($draft, 'HASH') && defined $draft->{author_user};
	return 0 unless UNIVERSAL::isa($user, 'HASH') && defined $user->{node_id};
	return 1 if $user->{node_id} == $draft->{author_user};

	# we may not have a complete node. Get needed info
	# jb notes: this is pretty unlikely, I think, but I'll leave it in

	unless ($draft->{publication_status}){
		($draft->{publication_status}, $draft->{collaborators}) = $this->{db}->sqlSelect('publication_status, collaborators', 'draft',"draft_id = $$draft{node_id}");
	}

	return 0 if $disposition eq "edit" && !$draft->{collaborators};

	my $STATUS = $this->{db}->getNodeById($$draft{publication_status});
	return 0 if !$STATUS || $$STATUS{type}{title} ne 'publication_status';

	# editors may read nuked and removed drafts (2014); editing them is still only for collaborators
	return 1 if ($STATUS->{title} eq "nuked" or $STATUS->{title} eq "removed") && $disposition ne "edit"
		&& ($this->isAdmin($user) || $this->isEditor($user));


	my $isEditor = $this->isEditor($user);

	my %equivalents = (
		nuked => 'private',
		removed => $isEditor ? 'public' : 'private',
		review => $isEditor ? 'public' : 'private',
	);

	my $status = $equivalents{$$STATUS{title}} || $$STATUS{title};
	return 0 if ($status eq 'private' and (not $$draft{collaborators} or $disposition eq "edit"));

	# locked users' drafts are private, except removed drafts for editors
	return 0 if (not $isEditor or $$STATUS{title} ne 'removed') and $this->{db}->sqlSelect('acctlock', 'user', "user_id=$$draft{author_user}");

	# findable is "visible to all logged-in users": found in searches and readable, like public
	# (but, like public, not editable -- that's for collaborators). The original canseedraft
	# htmlcode let anyone logged in read a findable draft; the port made it search-only (#4641).
	return 1 if(($status eq 'public' or $status eq 'findable') and $disposition ne "edit");

	# shared draft or edit check. Check if this user can see/edit
	my @collab_names = split ',', ($$draft{collaborators} // '');
	my $UG = undef;

	my $user_title = $user->{title} // '';
	foreach (@collab_names){
		$_ =~ s/^\s*|\s*$//g;
		return 1 if lc($_) eq lc($user_title) or lc($_) eq 'everybody';
		if ($UG = $this->{db}->getNode($_, 'usergroup')){
			# every member of a listed usergroup is a collaborator
			my %collab_ids = map { $_->{node_id} => 1 } @{$this->{db}->selectNodegroupFlat($UG)};
			return 1 if $collab_ids{$$user{node_id}};
		}
	}

	return 0;


}

#############################################################################
#	Sub
#		cleanNodeName
#
#	Purpose
#		We limit names of nodes so that they cannot contain certain
#		characters.  This is so users can't play games with the names
#		of their nodes.
#
#	Parameters
#		$nodename - the raw name that the user has given
#
#	Returns
#		The name after we have cleaned it up a bit
#
sub cleanNodeName
{
	my ($this, $nodename, $removeSpaces) = @_;

	$removeSpaces = 1 if !defined $removeSpaces;
	$nodename //= '';

	# For some reason, searching for ? hoses the search engine.
	$nodename = "" if($nodename eq "?");

	$nodename =~ tr/[]|<>//d;
	$nodename =~ s/&quot;/"/g;
	$nodename =~ s/^\s*|\s*$//g if $removeSpaces;
	$nodename =~ s/\s+/ /g if $removeSpaces;

	return $nodename;
}

sub commifyNumber
{
	my ($this, $number) = @_;
	return 0 unless defined $number;
	1 while $number =~ s/^([-+]?\d+)(\d{3})/$1,$2/;
	return $number;
}

# Originally in the htmlcode 'get ips'. Taken unmodified.

sub intFromAddr
{
	my ($this, $addr) = @_;
	return unless $addr =~ /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/;
	return (
		(int $1) * 256*256*256 
		+ (int $2) * 256 * 256
		+ (int $3) * 256
		+ (int $4)
	);
}

# Originally in the htmlcode 'get ips'.

sub isIpRoutable
{
	my ($this,$addr) = @_;
	my $intAddr = $this->intFromAddr($addr);

	# Presume an address we don't recognize is routable
	#  primarily for IPv6 purposes
	return 1 if !defined $intAddr;

	my $unroutable = [
		{ 'addr' => '0.0.0.0',       'bits' => 8 },
		{ 'addr' => '10.0.0.0',      'bits' => 8 },
		{ 'addr' => '127.0.0.0',     'bits' => 8 },
		{ 'addr' => '169.254.0.0',   'bits' => 16 },
		{ 'addr' => '172.16.0.0',    'bits' => 12 },
		{ 'addr' => '192.168.0.0',   'bits' => 16 },
	];

	my $maxAddr = $this->intFromAddr('255.255.255.255');

	foreach my $block (@$unroutable) {
		my $maskBits = 32 - $$block{bits};
		my $mask = ($maxAddr << $maskBits) & $maxAddr;
		my $blockAddr = $this->intFromAddr($$block{addr});
		return 0 if (($blockAddr & $mask) == ($intAddr & $mask));
	}

	return 1;
};

# The client's address. Each proxy in front of the app (the load balancer, then Apache)
# appends the address it received the request from to X-Forwarded-For, and REMOTE_ADDR is
# the last hop. So the client is the rightmost address that isn't one of our own hops;
# entries to its left were supplied by the client and are ignored. When every address is
# one of ours (local development), the leftmost is used.
#
# Returns one address: as a one-element list in list context (empty if there's none), or
# as a string ('' if none).
sub getIp
{
	my ($this) = @_;

	my @chain = grep { length }
		map { my $a = $_; $a =~ s/^\s+|\s+$//g; $a }
		split /,/, join(',', $ENV{HTTP_X_FORWARDED_FOR} // '', $ENV{REMOTE_ADDR} // '');

	my $addr = '';
	foreach my $candidate (reverse @chain) {
		$addr = $candidate;
		last unless $this->is_proxy_hop($candidate);
	}

	return wantarray ? (length($addr) ? ($addr) : ()) : $addr;
}

# True for addresses that can only be our own infrastructure (the load balancer inside the
# VPC, Docker, localhost): private, loopback and link-local IPv4 and IPv6.
sub is_proxy_hop
{
	my ($this, $addr) = @_;
	return 0 unless defined $addr && length $addr;

	my $v4 = $addr =~ /^::ffff:(\d+\.\d+\.\d+\.\d+)$/i ? $1 : $addr;
	if ($v4 =~ /^\d+\.\d+\.\d+\.\d+$/) {
		return $this->isIpRoutable($v4) ? 0 : 1;
	}
	# IPv6 loopback, unique-local (fc00::/7) and link-local (fe80::/10)
	return 1 if $addr =~ /^(?:::1|f[cd][0-9a-f]{0,2}:|fe[89ab][0-9a-f]?:)/i;
	return 0;
}

sub isInfectedIp
{
	my ($this, $ip) = @_;
	return scalar(grep {$_ eq $ip} @{$this->{conf}->infected_ips} );
}

#############################################################################
#	Sub
#		escape
#
#	Purpose
#		This encodes characters that may interfere with HTML/perl/sql
#		into a hex number preceeded by a '%'.  This is the standard HTML
#		thing to do when uncoding URLs.
#
#	Parameters
#		$esc - the string to encode.
#
#	Returns
#		Then escaped string
#
sub escape
{
	my ($this) = shift;
	my ($esc) = @_;

	$esc =~ s/(\W)/sprintf("%%%02x",ord($1))/ge;
	
	return $esc;
}

#############################################################################
#	Sub
#		unescape
#
#	Purpose
#		Convert the escaped characters back to normal ascii.  See escape().
#
#	Parameters
#		An array of strings to convert
#
#	Returns
#		Nothing useful.  The array elements are changed.
# Note: now that this lives in Everything::Application instead of Everything.pm, I think this is unused, but I'm going to leave it just in case
#
sub unescape
{
	my $this = shift;
	foreach my $arg (@_)
	{
		tr/+/ /;
		$arg =~ s/\%(..)/chr(hex($1))/ge;
	}
	
	return 1;
}

sub getVarHashFromStringFast
{
	my $this = shift;
	my $varString = shift;

	# Return empty hash if varString is undefined or empty
	return () unless defined($varString) && length($varString) > 0;

	my @parts = split(/[=&]/, $varString);

	# If odd number of elements (malformed string), discard the last orphan element
	# This handles cases like "key1=value1&key2" by keeping key1=value1 and discarding key2
	pop @parts if (@parts % 2 != 0);

	my %vars = @parts;
	foreach (keys %vars) {
		# Set undefined values to empty string (handles "&var=&var2=1" -> var='', var2='1')
		$vars{$_} = '' unless defined($vars{$_});
		$vars{$_} =~ tr/+/ /;
		$vars{$_} =~ s/\%(..)/chr(hex($1))/ge;
		if ($vars{$_} eq ' ') { $vars{$_} = ""; }
	}
	return %vars;
}

sub getVarStringFromHash
{
	my $this = shift;

	# Work on a copy: the caller's hash is usually still in use (a node's VARS, a request's
	# $VARS), and the blank-to-space step below would turn every false setting in it into " ",
	# which Perl reads as true for the rest of the request (#4751).
	my $varHash = { %{ shift() || {} } };

	# Clean out the keys that have do not have a value.
	foreach (keys %$varHash) {
		# Remove deleted value so they aren't saved
		if (!defined $$varHash{$_}) {
			delete $$varHash{$_};
		}
		# But set blank strings to a single space so
		#  they aren't lost.
		$$varHash{$_} = " " unless $$varHash{$_};
	}
	
	my $varStr =
		join("&", map { $_."=".$this->escape($$varHash{$_}) } (sort keys %$varHash) );
	return $varStr
}

sub cloak {
  my ($this, $user, $vars) = @_;
  my $setvarflag = undef;
  $setvarflag = 1 unless $vars; 
  $vars ||= getVars $user;
  
  $$vars{visible}=1;
  Everything::setVars($user, $vars) if $setvarflag;
  return $this->{db}->sqlUpdate('room', {visible => 1}, "member_user=".$this->{db}->getId($user));
}

sub uncloak {
  my ($this, $user, $vars) = @_;
  my $setvarflag = undef;
  $setvarflag = 1 unless $vars; 
  $vars ||= getVars $user;
  
  $$vars{visible}=0;
  Everything::setVars($user, $vars) if $setvarflag;
  return $this->{db}->sqlUpdate('room', {visible => 0}, "member_user=".$this->{db}->getId($user));
}

sub insertIntoRoom {
  my ($this, $ROOM, $U, $V) = @_;

  $this->{db}->getRef($U);
  $V ||= Everything::getVars($U);
  my $user_id=$this->{db}->getId($U);
  my $room_id=$this->{db}->getId($ROOM);
  $room_id = 0 unless $ROOM;
  my $vis = undef; $vis = $$V{visible} if exists $$V{visible};
  $vis ||= 0;
  my $borgd = 0;
  $borgd = 1 if $$V{borged};

  return $this->{db}->sqlInsert("room"
    , {
            room_id => $room_id,
            member_user => $user_id,
            nick => $$U{title},
            borgd => $borgd,
            experience => $$U{experience},
            visible => $vis,
            op => ($this->isAdmin($U) || 0)
    }
    , {
            nick => $$U{title},
            borgd => $borgd,
            experience => $$U{experience},
            visible => $vis,
            op => ($this->isAdmin($U) || 0)
    }
  );
}

sub changeRoom {
  my ($this, $user, $ROOM, $force) = @_;
  $this->{db}->getRef($user);

  return if $this->isSuspended($user, "changeroom") and not $force;

  my $room_id=$this->{db}->getId($ROOM);
  $room_id=0 unless $ROOM;

  unless ($$user{in_room} == $room_id) {
    $$user{in_room} = $room_id;
    $this->{db}->update_node_except_balances($user, -1);
  }
  $this->{db}->sqlDelete("room", "member_user=".$this->{db}->getId($user));

  return $this->insertIntoRoom($ROOM, $user);
}

sub canEnterRoom {
  my ($this, $NODE, $USER, $VARS) = @_;

  # Admins can always enter any room (including locked rooms)
  return 1 if $this->isAdmin($USER);

  # Check if room is locked
  return 0 if $NODE->{roomlocked};

  my $room_node = undef;
  my $func_name = undef;

  $room_node = $NODE;

  # Convert room title to function name (same pattern as document.pm)
  $func_name = lc( $room_node->{title} );
  $func_name =~ s/[^a-z0-9]+/_/g;
  $func_name =~ s/^_+|_+$//g;    # Remove leading/trailing underscores

  # Check if delegation exists and call it
  if ( my $delegation = Everything::Delegation::room->can($func_name) )
  {
    return $delegation->( $USER, $VARS, $this );
  }

  # Default: allow entry for rooms without delegation
  return 1;
}

sub inRoomUsers {
  my ($this) = @_;

  my $csr=$this->{db}->sqlSelectMany("*", 'room');

  my $ROOM = {};
  while (my $MEMBER = $csr->fetchrow_hashref) {
     $ROOM->{$$MEMBER{room_id}}{$$MEMBER{member_user}} = $MEMBER;
  }
  $csr->finish;

  return $ROOM;
}

sub refreshRoomUsers {
  my ($this) = @_;

  my $ROOM = $this->inRoomUsers;
  my $actions = [];
  my $csr = $this->{db}->sqlSelectMany("user_id", "user", "lasttime > TIMESTAMPADD(SECOND, -".$this->{conf}->logged_in_threshold.", NOW())");
  $csr->execute;

  while (my ($U) = $csr->fetchrow) {
    $U = $this->{db}->getNodeById($U);
    my $V = Everything::getVars($U);
    my $room_id = $$U{in_room};
    my $user_id = $$U{user_id};

    if (exists ($ROOM->{$room_id}{$user_id})) {
      #the user is still in the room
      delete $ROOM->{$room_id}{$user_id};
    } else {
      #the user needs to be inserted into the room table
      $this->insertIntoRoom($room_id, $U, $V);
      push(@$actions, {"action" => "entrance", "room" => $room_id, "user" => $U->{node_id}})
    }
  }
  $csr->finish;

  #remove everyone who's left a room
  foreach my $room_id (keys %$ROOM) {
    foreach (keys %{ $ROOM->{$room_id}}) {
      $this->{db}->sqlDelete("room", "room_id=$room_id and member_user=$_");

      push(@$actions, {"action" => "departure", "room" => $room_id, "user" => $_})
    }
  }
  return $actions;
}

sub getRoomData {
  my ($this, $room_id) = @_;

  my $room_data = {};

  # Get room name
  if ($room_id == 0) {
    $room_data->{roomName} = 'outside';
  } else {
    my $room = $this->{db}->getNodeById($room_id);
    $room_data->{roomName} = $room->{title} if $room;
  }

  # Get room topic from Room Topics setting node
  my $settingsnode = $this->{db}->getNode('Room Topics', 'setting');
  if ($settingsnode) {
    my $topics = $this->getVars($settingsnode);
    if ($topics && defined $topics->{$room_id}) {
      $room_data->{roomTopic} = $topics->{$room_id};
    }
  }

  return $room_data;
}

sub logUserIp {
  my ($this, $user, $vars) = @_;
  return if $this->isGuest($user);

  my @addrs = $this->getIp();
  my $addr = join ',', @addrs;
  return unless $addr;

  return if (defined($vars->{ipaddy}) and $vars->{ipaddy} eq $addr);
  $vars->{ipaddy} = $addr;

  my $hour_limit = 24;
  my $ipquery = qq|SELECT DISTINCT iplog_ipaddy FROM iplog WHERE iplog_user = $$user{user_id} AND iplog_time > DATE_SUB(NOW(), INTERVAL $hour_limit HOUR)|;

  my $previous_addrs = $this->{db}->getDatabaseHandle()->selectall_arrayref($ipquery);
  my %ignore_addrs = ( );

  map { $ignore_addrs{$$_[0]} = 1; } @$previous_addrs if ($previous_addrs);

  map {
    $this->{db}->sqlInsert("iplog", {iplog_user => $$user{user_id}, iplog_ipaddy => $_}) if !$ignore_addrs{$_};
    } @addrs;

  my $infected = grep { $this->isInfectedIp($_) } @addrs;

  if ($infected) {
    $$vars{infected} = 1;
  }

  return;
}

# Whether a user may read a node: the node type's readers plus any per-node rule the node's
# Everything::Node class adds in can_read_node (drafts, discussions, collaborations). Takes the node
# and user as blessed nodes, hashrefs or ids.
sub can_read_node_as
{
  my ($this, $node, $user) = @_;
  my $N = blessed($node) ? $node : $this->node_by_id(ref($node) ? $node->{node_id} : $node);
  my $U = blessed($user) ? $user : $this->node_by_id(ref($user) ? $user->{node_id} : $user);
  return 0 unless $N && $U;
  return $N->can_read_node($U) ? 1 : 0;
}

# Node Forbiddance: an admin-set nodelock row keyed on the user's id (see the Node Forbiddance
# page). Takes a user node (blessed or hashref) or id; returns true if the user is forbidden.
sub is_node_forbidden
{
  my ($this, $user) = @_;
  my $user_id = blessed($user) ? $user->node_id : ref($user) ? $user->{node_id} : $user;
  $user_id = int($user_id || 0);
  return 0 unless $user_id;
  return $this->{db}->sqlSelect('nodelock_node', 'nodelock', "nodelock_node=$user_id") ? 1 : 0;
}

# Whether a user may publish writeups: not on Node Forbiddance and not suspended from writeups.
# Takes a user node (blessed or hashref).
sub can_publish_writeups
{
  my ($this, $user) = @_;
  my $USER = blessed($user) ? $user->NODEDATA : $user;
  return 0 unless ref($USER) eq 'HASH' && $USER->{node_id};
  return 0 if $this->is_node_forbidden($USER);
  return 0 if $this->isSuspended($USER, 'writeup');
  return 1;
}

#############################################################################
#	Sub
#               isSuspended
#
#       Purpose
#               Checks the suspension table for access to a certain feature.
#
#       Parameters        
#               $usr - The user to check if they are suspended
#               $sustype - The type of suspension to check
#                        
#       Returns       
#               the suspension_id if suspended for the type
#               undef otherwise
#

sub isSuspended              
{
  my ($this, $usr, $sustype) = @_;

  return unless $usr and $sustype;

  if(!UNIVERSAL::isa($sustype, "HASH"))
  {
    $sustype = $this->{db}->getNode($sustype, "sustype");
    return unless $sustype;
  }

  my $suspension_info = $this->{db}->sqlSelectHashref("*", "suspension", "suspension_user=$$usr{node_id} and suspension_sustype=$$sustype{node_id}");
 
  return unless $suspension_info->{suspension_id};
 
  # Because the "ends" behavior was added well after the other suspension code was in place, we're going to assume that
  # the old behavior of '0' means never ends
  if(not defined($suspension_info->{ends}) or $this->convertDateToEpoch($suspension_info->{ends}) == 0 )
  {
    # Indefinite suspension
    return $suspension_info;
  }

  if($this->convertDateToEpoch($suspension_info->{ends}) <= time())
  {
    # Time has been served
    $this->unsuspendUser($usr, $sustype);
    return;
  }else{
    # Suspension still valid
    return $suspension_info;
  }
}

sub suspendUser
{
  my ($this, $usr, $sustype, $suspendedby, $duration) = @_;
  return unless $usr and $sustype;

  if(!UNIVERSAL::isa($sustype, "HASH"))
  {
    $sustype = $this->{db}->getNode($sustype, "sustype");
    return unless $sustype;
  }
  
  $this->{db}->getRef($suspendedby);

  if($this->isSuspended($usr, $sustype))
  {
     $this->unsuspendUser($usr, $sustype);
  }

  my $suspension_info = { suspension_user => $usr->{node_id}, suspendedby_user => $suspendedby->{node_id}, suspension_sustype => $sustype->{node_id}};
  $suspension_info->{ends} = $this->convertEpochToDate(time()+$duration) if $duration;

  return $this->{db}->sqlInsert("suspension", $suspension_info );
}

sub unsuspendUser
{
  my ($this, $usr, $sustype) = @_;
  return unless $usr and $sustype;

  if(!UNIVERSAL::isa($sustype, "HASH"))
  {
    $sustype = $this->{db}->getNode($sustype, "sustype");
    return unless $sustype;
  }
  
  return $this->{db}->sqlDelete("suspension", "suspension_user=$$usr{node_id} and suspension_sustype=$$sustype{node_id}");
}



#############################################################################
# Sub
#   escapeAngleBrackets
#
# Purpose
#   Escapes angle brackets but *only* if they're not inside square
#   brackets. This is intended for bits of user input that is not
#   allowed to have any HTML but is allowed bracket [linking].
#
# Parameters
#   $text - the text  to escape
#
# Returns
#   The escaped text
sub escapeAngleBrackets{
  my ($this, $text) = @_;

  #These two lines do regexp magic (man perlre, grep down to
  #assertions) to escape < and > but only if they're not inside
  #brackets. They're a bit inefficient, but since they text they're
  #working on is usually small, it's all good. --[Swap]

  $text =~ s/((?:\[(.*?)\])|>)/$1 eq ">" ? "&gt;" : "$1"/egs;
  $text =~ s/((?:\[(.*?)\])|<)/$1 eq "<" ? "&lt;" : "$1"/egs;

  return $text;
}

sub getHRLF
{
  my ($this, $user) = @_;
  $$user{numwriteups} ||= 0;
  return 1 if $$user{numwriteups} < 25;
  return $$user{HRLF} if $$user{HRLF};
  my $hrstats = Everything::getVars($this->{db}->getNode("hrstats", "setting"));

  return 1 unless $$user{merit} > $$hrstats{mean};
  return 1/(2-exp(-(($$user{merit}-$$hrstats{mean})**2)/(2*($$hrstats{stddev})**2)));
}

sub getNodeNotes
{
  my ($this, $node) = @_;
  my $DB = $this->{db};

  return [] unless $node;

  my $notelist = undef;
  my $node_type = $$node{type}{title};

  if ($node_type eq 'writeup')
  {
    # Include e2node & other writeups
    # Handle case where parent_e2node might be missing (data integrity issue)
    my $where_clause = "nodenote_nodeid = $$node{node_id}";
    if ($$node{parent_e2node}) {
      $where_clause = "(nodenote_nodeid = $$node{node_id}"
        . " OR nodenote_nodeid = $$node{parent_e2node})";
    }
    $notelist = $DB->sqlSelectMany(
      'nodenote.notetext, nodenote.nodenote_id, nodenote.nodenote_nodeid, nodenote.noter_user, nodenote.timestamp'
      , 'nodenote'
      , "$where_clause ORDER BY nodenote_nodeid, timestamp, nodenote_id");
  }
  elsif ($node_type eq 'e2node')
  {
    # Include writeups
    $notelist = $DB->sqlSelectMany(
      'nodenote.notetext, nodenote.nodenote_id, nodenote.nodenote_nodeid, nodenote.noter_user, nodenote.timestamp, node.author_user'
      , 'nodenote'
      . " LEFT OUTER JOIN writeup ON writeup.writeup_id = nodenote_nodeid"
      . " LEFT OUTER JOIN node ON node.node_id = writeup.writeup_id"
      , "(nodenote_nodeid = $$node{node_id}"
      . " OR writeup.parent_e2node = $$node{node_id})"
      . " ORDER BY nodenote_nodeid, timestamp, nodenote_id");
  }
  else
  {
    $notelist = $DB->sqlSelectMany(
      'nodenote.notetext, nodenote.nodenote_id, nodenote.nodenote_nodeid, nodenote.noter_user, nodenote.timestamp'
      , 'nodenote'
      , "nodenote_nodeid = $$node{node_id}"
      . " ORDER BY timestamp, nodenote_id");
  }

  my @notes = ();
  return \@notes unless $notelist;

  while (my $note = $notelist->fetchrow_hashref)
  {
    # Legacy format check: noter_user = 1 means author was encoded in notetext
    if ($note->{noter_user} && $note->{noter_user} == 1) {
      # Legacy format: author is embedded in notetext, mark as version 1
      $note->{legacy_format} = 1;
    } elsif ($note->{noter_user}) {
      # Modern format: look up noter username (0 = system note, no username)
      my $noter = $DB->getNodeById($note->{noter_user});
      $note->{noter_username} = $noter->{title} if $noter;
    }
    push @notes, $note;
  }

  return \@notes;
}

sub refreshVotesAndCools
{
  my ($this, $user, $vars) = @_;
  my ($time) = split " ", ($$user{lasttime} || '');
  my $votes_before = $$user{votesleft} // 0;

 if (not $this->isGuest($user)
  and (not exists $$vars{votetime} or $$vars{votetime} ne $time)) {
   
   my $VOTES = Everything::getVars($this->{db}->getNode('level votes', 'setting'));
   my $COOLS = Everything::getVars($this->{db}->getNode('level cools', 'setting'));

   $$user{level} = undef;
   my $lvl = $this->getLevel($user);
   $$user{level} = $lvl;
   if (exists $$VOTES{$lvl} and $$VOTES{$lvl} =~ /^\d+$/) {
     $$user{votesleft} = $$VOTES{$lvl};
   }
   
  if (exists $$COOLS{$lvl} and $$COOLS{$lvl} =~ /^\d+$/) {
     $$vars{cools} = $$COOLS{$lvl};
   }
   $$vars{votesrefreshed} ||= 0;
   $$vars{votesrefreshed}++;
   $$vars{votetime} = $time;

   # Saved with the votes, not at the end of the page: a request that stops before then (a HEAD, a
   # redirect) has had today's refill too
   Everything::setVars($user, $vars);
 }

 $$user{votesleft} = 0 if $this->isSuspended($user, "vote");
 $$vars{cools} = 0 if $this->isSuspended($user, "cool");

 # Saved here: the settings save at the end of the page leaves the member's balances alone
 $this->set_votesleft($user) if !$this->isGuest($user) && $$user{votesleft} != $votes_before;

 return;
}


##########################################################################
#	insertVote -- inserts a users vote into the vote table
#
#	note, since user and node are the primary keys, the insert will fail
#	if the user has already voted on a given node.
#
sub insertVote {
	my ($this, $node, $user, $weight) = @_;
	my $ret = $this->{db}->sqlInsert('vote', { vote_id => $this->{db}->getId($node),
		voter_user => $this->{db}->getId($user),
		weight => $weight,
		-votetime => 'now()'
		});
	return 0 unless $ret;
	#the vote was unsucessful

	return 1;
}

##########################################################################
#	hasVoted -- checks to see if the user has already voted on this Node
#
#	this is a primary key lookup, so it should be very fast
#
sub hasVoted {
	my ($this, $node, $user) = @_;

	my $VOTE = $this->{db}->sqlSelect("*", 'vote', "vote_id=".$this->{db}->getId($node)." 
		and voter_user=".$this->{db}->getId($user));

	return 0 unless $VOTE;
	return $VOTE;
}

#########################################################################
#
#	record_vote
#
#	Record a vote on a writeup, or change one: the vote itself, the voter's
#	remaining votes, the writeup's totals and the rewards. The caller has
#	checked that the voter may cast it. $old_weight is the voter's existing
#	vote on the writeup, if they're changing it; changing a vote uses none.
#	Returns false if the vote couldn't be saved.
#
sub record_vote {
	my ($this, $writeup, $voter, $weight, $old_weight) = @_;
	my $writeup_id = int($this->{db}->getId($writeup));

	if (defined $old_weight) {
		# A changed vote keeps its first votetime and records when it changed
		# (the reputation graph orders by the later of the two)
		return 0 unless $this->{db}->sqlUpdate('vote', { weight => $weight, -revotetime => 'NOW()' },
			'voter_user=' . int($this->{db}->getId($voter)) . " AND vote_id=$writeup_id");
	} else {
		return 0 unless $this->insertVote($writeup, $voter, $weight);
	}

	$this->add_to_user($voter, 'votesleft', -1) unless defined $old_weight;
	$this->sync_vote_totals($writeup_id);
	$this->reward_vote($writeup, $voter, $weight, $old_weight);
	return 1;
}

#########################################################################
#
#	remove_vote
#
#	Take back a vote: the vote itself, the writeup's totals and the author's XP
#	from it, and give the voter the vote back to use again. The voter keeps any
#	GP it earned. Returns false if there was no vote.
#
sub remove_vote {
	my ($this, $writeup, $voter) = @_;
	my $writeup_id = int($this->{db}->getId($writeup));
	my $where = 'voter_user=' . int($this->{db}->getId($voter)) . " AND vote_id=$writeup_id";

	my $weight = $this->{db}->sqlSelect('weight', 'vote', $where);
	return 0 unless defined $weight;
	return 0 unless int($this->{db}->sqlDelete('vote', $where) || 0);

	$this->add_to_user($voter, 'votesleft', 1);
	$this->sync_vote_totals($writeup_id);
	$this->adjust_author_vote_xp($writeup, -1) if $weight > 0;
	return 1;
}

#########################################################################
#
#	sync_vote_totals
#
#	Recount a writeup's stored reputation and vote total from the vote
#	table, the source of truth (adding to the stored numbers let them drift,
#	#4137 et al; jobs/job_reconcile_rep_and_cools.pl does the same recount).
#
sub sync_vote_totals {
	my ($this, $writeup_id) = @_;
	$writeup_id = int($writeup_id);

	# A fresh copy, so updateNode has only these two columns to write. It also
	# tells the other workers the writeup changed.
	my $node = $this->{db}->getNodeById($writeup_id, 'force');
	my ($reputation, $total) = $this->{db}->sqlSelect(
		'COALESCE(SUM(weight),0), COUNT(*)', 'vote', "vote_id=$writeup_id"
	);
	return unless $node && defined $total;

	$$node{reputation} = $reputation;
	$$node{totalvotes} = $total;
	return $this->{db}->updateNode($node, -1);
}

#########################################################################
#
#	reward_vote
#
#	XP and GP for a vote that has just been recorded. $old_weight is the
#	voter's earlier vote on the writeup, if they're changing it.
#
#	The author gains 1 XP for an upvote, and loses it again if the vote is
#	changed to a downvote. The voter has a chance at 1 GP for a new vote.
#
sub reward_vote {
	my ($this, $writeup, $voter, $weight, $old_weight) = @_;

	my $was_up = ($old_weight || 0) > 0;
	my $xp = $weight > 0 ? ($was_up ? 0 : 1) : ($was_up ? -1 : 0);
	$this->adjust_author_vote_xp($writeup, $xp) if $xp;

	$this->adjustGP($voter, 1) if !defined $old_weight && rand(1.0) < $this->vote_gp_chance;
	return;
}

# Add to (or take from) the XP a writeup's author has from votes
sub adjust_author_vote_xp {
	my ($this, $writeup, $xp) = @_;
	return unless $$writeup{author_user} && $$writeup{author_user} != $Everything::CONF->guest_user;
	my $author = $this->{db}->getNodeById($$writeup{author_user});
	$this->adjustExp($author, $xp) if $author && $$author{type}{title} eq 'user';
	return;
}

# How likely a new vote is to earn the voter a GP, from 0 to 1
sub vote_gp_chance {
	my ($this) = @_;
	my $settings = Everything::getVars($this->{db}->getNode('vote settings', 'setting'));
	return ($settings || {})->{voterExpChance} || 0;
}

###################################################################
#
#	getVotes
#
#	get votes for a certain node.  returns
#	a list of vote hashes.  If you specify a user, it returns
#	only the vote hash for the users vote (if exists)
#
sub getVotes {
	my ($this, $node, $user) = @_;

	return $this->hasVoted($node, $user) if $user;

	my $csr = $this->{db}->sqlSelectMany("*", "vote", "vote_id=".getId($node));
	my @votes;

	while (my $VOTE = $csr->fetchrow_hashref()) {
		push @votes, $VOTE;
	}
	
	return @votes;
}

##########################################################################
#	adjustGP
#
#	Add to a user's GP (or take from it). Does nothing for a user who has
#	opted out of GP, and returns false.
#
sub adjustGP {
	my ($this, $user, $points) = @_;
	$this->{db}->getRef($user);
	my $V = Everything::getVars($user);
	return if defined $$V{GPoptout};
	return $this->add_to_user($user, 'GP', $points);
}

##########################################################################
#	adjustExp
#
#	Add to a user's experience points (or take from them)
#
sub adjustExp {
	my ($this, $user, $points) = @_;
	$this->{db}->getRef($user);
	return $this->add_to_user($user, 'experience', $points);
}

##########################################################################
#	add_to_user
#
#	Add $amount to one of a user's numbers (GP, experience, votesleft).
#
#	The database does the adding, and no other column is written. updateNode
#	would write back every column where this worker's copy differs from the
#	database, and the user being rewarded is often busy elsewhere: it could
#	undo what they just spent, or lose one of two rewards arriving together.
#
#	$user is kept in step with the new value.
#
sub add_to_user {
	my ($this, $user, $column, $amount) = @_;
	die "add_to_user: not a user number: $column\n" unless $column =~ /\A(?:GP|experience|votesleft)\z/;
	return 0 unless ref($user);

	my $db = $this->{db};
	my $user_id = int($db->getId($user) || 0) or return 0;
	$amount = int($amount || 0);
	return 1 unless $amount;

	$db->sqlUpdate('user', { "-$column" => "$column + ($amount)" }, "user_id=$user_id") or return 0;
	my $now = $db->sqlSelect($column, 'user', "user_id=$user_id");
	return 0 unless defined $now;
	$$user{$column} = $now;
	$this->_member_changed($user, $user_id);
	return 1;
}

# Save a member's votesleft as it is in $user: the daily refill
sub set_votesleft {
	my ($this, $user) = @_;
	my $user_id = int($this->{db}->getId($user) || 0) or return 0;
	$this->{db}->sqlUpdate('user', { votesleft => int($$user{votesleft} || 0) }, "user_id=$user_id") or return 0;
	$this->_member_changed($user, $user_id);
	return 1;
}

# Every worker reloads the user. This worker keeps its cached copy only if that's the one
# updated here.
sub _member_changed {
	my ($this, $user, $user_id) = @_;
	my $db = $this->{db};
	my $cached = $db->{cache}->getCachedNodeById($user_id);
	if ($cached && $cached == $user) {
		$db->{cache}->bumpVersionAndRecache($user);
	} else {
		$db->{cache}->incrementGlobalVersion($db->getNodeById($user_id, 'light'));
		$db->{cache}->removeNode($cached) if $cached;
	}
	return 1;
}

##########################################################################
#	remembered_change
#
#	How much one of a member's numbers (experience, GP) has changed since
#	it was last remembered in $vars->{$key} (oldexp, oldGP), for the
#	"You gained" messages. Remembers the current value, unless $keep is set.
#
#	A remembered 0 comes back from the vars string as "" (false values are
#	stored as a space), so a blank counts as 0. A value that was never
#	remembered, or isn't a number, is remembered now and counts as no
#	change, so a member's whole balance is never reported as a gain.
#
sub remembered_change {
	my ($this, $vars, $key, $current, $keep) = @_;
	$current = int($current || 0);

	my $old = $vars->{$key};
	$old = 0 if defined $old && $old =~ /\A\s*\z/;
	my $known = defined $old && $old =~ /\A-?\d+\z/;

	$vars->{$key} = $current unless $known && $keep;
	return $known ? $current - $old : 0;
}

sub urlDecode
{
  my $this = shift;

  foreach my $arg (@_)
  {
    tr/+/ / if $_;
    $arg =~ s/\%(..)/chr(hex($1))/ge;
  }

  return $_[0];
}

######################################################################
#	sub
#		tagApprove
#
#	purpose
#		determines whether or not a tag (and its specified attributes)
#		are approved or not.  Returns the cleaned tag.  Used by cleanupHTML
#
sub tagApprove
{
  my ($this, $close, $tag, $attr, $APPROVED) = @_;

  $tag = uc($tag) if (exists $$APPROVED{uc($tag)});
  $tag = lc($tag) if (exists $$APPROVED{lc($tag)});
	
  if (exists $$APPROVED{$tag})
  {
    unless ( $close )
    {
      if ( $attr )
      {
        if ( $attr =~ qr/\b(\w+)\b\=['"]?(\w+\b%?)["']?/i )
        {
          my ( $name , $value ) = ( $1 , $2 ) ;
          return '<'.$close.$tag.' '.$name.'="'.$value.'">' if ( $$APPROVED{$tag} =~ /\b$name\b/i ) ;
          return '<'.$close.$tag.' '.$name.'="'.$value.'">' if $$APPROVED{ noscreening } ;
        }
      }
    }
    return '<'.$close.$tag.'>' ;
  } else {
    return '' unless $$APPROVED{ noscreening } ;
    $$APPROVED{$tag} .= '' ;
    return $this->tagApprove($close,$tag,$attr,$APPROVED);
  }
}

######################################################################
#	Sub
#		cleanupHTML
#	Purpose
#		This function cleans up ragged HTML (such as may be
#		encountered in a writeup), performing three main
#		functions:
#		  * Tag screening, a la htmlScreen
#		  * Tag balancing, ensuring that all tags are closed
#		  * Table sanitisation, ensuring table elements are
#		    correctly nested. 
#       Params
#               text -- the text/html to filter
#               approved -- ref to hash where approved tags are keys.
#                   Null means all HTML will be taken out.
#                   { noscreening => 1 } means no HTML will be taken out.
#		preapproved_ref -- ref to hash/cache of 'pre-approved'
#		    tags.
#               debug -- a function to render a debug message into HTML.
#
#       Returns
#               The text stripped of any HTML tags that are not
#               approved, balanced and cleaned up.
#		
#	Limitations:
#		  * Input is assumed to be HTML 4.0, not XHTML.
#		  * Tags with optional closing elements are not
#		    explicitly closed.
#		  * HTML does not recognise the XML empty element
#		   format, so we do not look for it explicitly.
#
#	Benchmarking on a Pentium M indicates that this process is
#	approximately 3% faster than the existing htmlScreen.  
#
#	Algorithm features:
# 		  * Scans tags with m//g construct
#		  * Stacks and unstacks nested tags on finding opening
#		    and closing
#		    tags.
#		  * Validates tags using a (persistent) memoisation
#		    cache mapping source tags to 'approved' tags with
#		    invalid tags or attributes stripped. Since most
#		    tags appearing in writeups will be repeated many
#		    times (eg. the '<p>' tags) the majority of tags
#		    should be  found in this cache.
#		  * Enforces correct table element nesting using a map
#		    of tag -> valid parent tag
# 		    For any element which has such a tag, the
# 		    immediate superior (ie. top of the stack) must
# 		    match.
# 
sub cleanupHTML {
    my ($this, $text, $approved, $preapproved_ref, $debug) = @_;
    my @stack;
    my ($result, $tag, $ctag) = ('', '', '');
    # Compile frequently-used regular exprs
    my $open_tag = qr'^<(\w+)(.*?)>(.*)'ms;
    my $close_tag = qr'^</(\w+)(.*?)>(.*)'ms;
    # Separate regexps to handle the (unlikely) case we encounter an
    # incomplete tag. The positional matches are the same as above.
    my $incomplete_open_tag = qr'^<(\w+)(.*)(.*)'ms;
    my $incomplete_close_tag = qr'^</(\w+)(.*)(.*)'ms;
    my $key;                      # Cache key
    my $approved_tag;
    my $outer_text;
    # Map of nested tags to mandatory direct parents.
    my %nest = ('tr' => { 'table' => 1, 'tbody' => 1, 'thead' => 1 },
		'tbody' => { 'table' => 1 },
		'thead' => { 'table' => 1 },
		'td' => { 'tr' => 1 },
		'th' => { 'tr' => 1 });
    my $nest_in;
    # Optional-close tag names. Mapping with a hash seems to be
    # something like twice as quick as using a single regexp.
    my %no_close = ('p' => 1, 'br' => 1, 'hr' => 1,
		    'img' => 1, 'input' => 1, 'link' => 1);
    
    # Delete any incomplete tags, including comments. These may be the result of truncating
    # source HTML, eg. for Cream of the Cool.
    $text = "" if not defined($text);
    $text =~ s/<[^>]*$//;
    $text =~ s/<!--(?:[^-]|-[^-]|--[^>])*$//gsm;
 
    # Scan tags by recognising text starting with '<'. Experiments with
    # Firefox show that malformed opening tags (missing the closing '>')
    # still count as opened tags, so we follow this behaviour.
    for ($text =~ m{(^[^<]+|<[^<]+)}mig) {
	if (/$open_tag/ || /$incomplete_open_tag/) {
	    # Opening tag.
	    $key = $1.$2;
	    $tag = lc $1;
	    $outer_text = $3;
	    $approved_tag = $preapproved_ref->{$key};
	    # Handle miss in the pre-approved tag map
	    unless (defined($approved_tag)) {
		$approved_tag = $this->tagApprove('', $1, $2,
					   $approved) || '';
		$preapproved_ref->{$key} = $approved_tag;
	    }
	    # Check correct nesting, and disapprove if not!
	    if (   ($nest_in = $nest{$tag})
		&& !$nest_in->{$stack[$#stack]}) {

		my @extra;
		my $opening;
		# Choose one of the parent tags, effectively at random
		my $missing;
		do {
			# Choose one of the parent tags, effectively at random
			$missing = (keys %$nest_in)[0];
		    unshift @extra, $missing;
		    $opening = '<'.$missing.'>'.$opening;
		    if ($debug) {
			$opening = ($debug->("Missing <$missing> before <$tag>")
				    . $opening);
		    }
		} while (   ($nest_in = $nest{$missing})
			 && !$nest_in->{$stack[$#stack]});
		push @stack, @extra;
		$result .= $opening;
	    }
	    if ($approved_tag) {
		push @stack, $tag;
	    } elsif ($debug) {
		$result .= $debug->("Disallowed tag <$tag>");
	    }
	    $result .= $approved_tag.$outer_text;
	} elsif (/$close_tag/ || /$incomplete_close_tag/) {
	    # Closing tag
	    my $closing = "";
	    my @popped = ();
	    $tag = lc $1;
	    $key = '/'.$1.$2;
	    $outer_text = $3;
	    $approved_tag = $preapproved_ref->{$key};
	    unless (defined($approved_tag)) {
		$approved_tag = $this->tagApprove('/', $1,
					   $2,
					   $approved) || '';
		$preapproved_ref->{$key} = $approved_tag;
	    }
	    if ($approved_tag) {
		# Before closing this element, close any unclosed
		# elements which have been opened since then. We find
		# the matching closing element by digging through the
		# stack to find the matching opening tag. On
		# encountering a close tag for an unopened tag, we dig
		# through the entire stack, and restore it on reaching
		# the bottom without finding the tag. This sounds
		# fairly expensive, but we make the following
		# assumptions:
		#   1. Unopened close tags will be infrequent in the
		#      source HTML, and 
		#   2. The stack will be short as structures are
		#      typically not deeply nested, hence searching
		#      and restoring it will be inexpensive.
		for (;;) {
		    $ctag = pop @stack;
		    push @popped, $ctag;
		    if ($ctag and $ctag eq $tag) {
			# Found the tag.
			last;
		    } elsif (defined($ctag)) {
			# Insert an extra closing tag.
			$closing .= "</$ctag>"
			    unless $no_close{$ctag};
			if ($debug) {
			    $result .= $debug->("Unclosed <$ctag>");
			}
		    } else {
			# Closed something
			# which was never
			# opened. Just ignore
			# it. Remove the tag
			# and restore the stack.
			s/^[^>]*>?//;
			@stack = reverse @popped;
			$approved_tag = '';
			$closing = '';
			if ($debug) {
			    $result .= $debug->("No matching open tag "
						. "for closing </$tag>");
			}
			last;
		    }
		}
	    } elsif ($debug) {
		$result .= $debug->("Disallowed tag </$tag>");
	    }
	    $result .= $closing.$approved_tag.$outer_text;
	} else {
	    # Plain text at the beginning of the text.
	    $result .= $_;
	}
    }
    # Close any remaining unclosed tags
    while (defined($ctag = pop @stack)) {
	unless ($no_close{$ctag}) {
	    $result .= "</$ctag>";
	    if ($debug) {
		$result .= $debug->("Unclosed <$ctag>");
	    }
	}
    }
    # Clear the prepapproved cache if it's too large.
    if (int(keys(%$preapproved_ref)) > 200) {
	%$preapproved_ref = ();
    }
    return $result;
}

#############################################################################
#	sub
#		htmlScreen
#
#	purpose
#		screen out html tags from a chunk of text
#		returns the text, sans any tags that aren't "approved_tags"
#   Now defers all the work to cleanupHTML
#
#	params
#		text -- the text to filter
#		approved_tags -- ref to hash where approved tags are keys.  Null means
#			all HTML will be taken out.
#

sub htmlScreen {
	my ($this, $text, $approved_tags) = @_;

  my $defang = HTML::Defang->new(
    "fix_mismatched_tags" => 1,
    "delete_defang_content" => 1
  );

  my $scrubber = HTML::Scrubber->new();
  $scrubber->rules(%{$this->get_html_rules()});
  return $defang->defang($scrubber->scrub($text));
}


#############################################################################
#       sub
#               breakTags
#
#       purpose
#               Insert paragraph tags where none are found
#

sub breakTags
{
  my ($this,$text) = @_;

  $text = "" unless(defined($text));
  # Format if necessary - adapted from [call]'s code from his own ecore
  unless ($text =~ /<\/?p[ >]/i || $text =~ /<br/i) {

    # Replace all newlines in inappropriate elementswith placeholders
    my @ignorenewlines = ("pre", "ol", "ul", "dl", "table");
    foreach my $currenttag (@ignorenewlines) {
      # match attributes in HTML tags by seeing everything up to the closing >

      while ($text =~ /<$currenttag((.*?)\n(.*?))<\/$currenttag/si) {
        my $temp = $1;
        $temp =~ s%\n%<e2 newline placeholder>%g;
        $text =~ s%<$currenttag((.*?)\n(.*?))</$currenttag%<$currenttag$temp</$currenttag%si;
      }

    }


    # Replace all leftover \ns with BRs, and BRBR with P
    $text =~ s%^\s*%%g;
    $text =~ s%\s*$%%g;
    $text =~ s%\n%<br>%g;
    $text =~ s%\s*<br>\s*<br>%</p>\n\n<p>%g;
    $text =~ s%\n\s*\n%</p>\n\n<p>%g;
    $text = '<p>' . $text . '</p>';
    my ($blocks) = "pre|center|li|ol|ul|h1|h2|h3|h4|h5|h6|blockquote|dd|dt|dl|p|table|td|tr|th|tbody|thead";
    $text =~ s"<p><($blocks)"<$1"g;
    $text =~ s"</($blocks)></p>"</$1>"g;
    # Clean up by replacing newlines placeholders with proper \ns again.
    #
    $text =~ s"<e2 newline placeholder>"\n"g;

  }

  return $text;
}

sub rewriteCleanEscape {
  my ($this, $string) = @_;
  return "" if not defined($string);
  # Single-encode. This used to double-encode (CGI::escape(CGI::escape(...)))
  # as a survival hack so titles with URL-special chars made it through the
  # old Apache→CGI→template round-trip. Once
  # Everything::HTML::_recover_route_params_from_request_uri started reading
  # REQUEST_URI directly and decoding once (#4060), double-encoded URLs
  # decoded to literal %XX in the looked-up title and missed every node —
  # the redirect-to-canonical path silently looped users on any title with
  # an apostrophe or ampersand (#4145, reported by Clockmaker 2026-05-27).
  # Must stay in sync with react/components/LinkNode.js and the helper.
  $string = _uri_escape_e2($string);
  # Cosmetic: collapse mid-string %20 to '+' for readability. The helper
  # decodes '+'→space, so this round-trips losslessly. Skip at start/end
  # and inside %20 runs — '+'s there parse oddly and look strange in URLs.
  $string =~ s/(?<!^)(?<!\%20)\%20(?!$)(?!\%20)/\+/gs;
  return $string;
}

sub urlGenNoParams {
  my ($this, $NODE, $noquotes) = @_;
  
  $NODE ||= "";
  if (not ref $NODE) {
    if ($noquotes) {
      return "/node/$NODE";
    }
    else {
      return "\"/node/$NODE\"";
    }
  } 

  my $retval = "";
  my $typeTitle = $$NODE{type}{title} || "";
  if ($typeTitle eq 'e2node') {
    $retval = "/title/".$this->rewriteCleanEscape($$NODE{title});
  }
  elsif ($typeTitle eq 'user') {
    $retval = "/$typeTitle/".$this->rewriteCleanEscape($$NODE{title});
  }
  elsif ($typeTitle eq 'writeup' || $typeTitle eq 'draft'){
  	# drafts and writeups have the same link for less breakage
    my $author = $this->{db}->getNodeById($NODE -> {author_user}, "light");

    #Some older writeups are buggy and point to an author who doesn't
    #exist anymore. --[Swap]
    if (ref $author) {
      $author = $author -> {title};
      my $title = $NODE -> {title};

      $title =~ s/ \([^\)]*\)$// if $typeTitle eq 'writeup'; #Remove the useless writeuptype

      $author = $this->rewriteCleanEscape($author);

      $retval = "/user/$author/writeups/".$this->rewriteCleanEscape($title);
    }
    else{
      $retval = "/node/".$this->{db}->getId($NODE);
    }
  }
  elsif ($$NODE{type}{restrictdupes} && $typeTitle && $$NODE{title}) {
    $retval = "/node/$typeTitle/"
              .$this->rewriteCleanEscape($$NODE{title});
  }
  else {
    my $id = $this->{db}->getId($NODE);
    $id = "" if not defined($id);
    $retval = "/node/$id";
  }

  if ($noquotes) {
    return $retval;
  } else {
    return '"'.$retval.'"';
  }

  return; # Make perlcritic happy
}

#############################################################################
#       sub
#               screenTable
# 
#       purpose
#               screen out broken tables
#               returns the HTML as it was for valid tables, otherwise helps to debug.
#
#       params
#               text -- the text to filter
#
# By [call] - see [edev: Tables and HTML Validation]
# Okay, in brief:
# fast 'cause it's optimised to the 'common' cases:
# Most writeups have no tables. Zoooom!
# Writeups that have tables will mostly have valid tables:
#   => Only a quick parse to validate.
# We 'enforce' the validity of tables by outputting debug info
#   for badly formed tables. This is UGLY so writeup authors will
#   fix 'em quick.
# In an HTMLcode, so compilation of this code is amortised.
# [screenHTML] should still be used, and can be used to control
#   attributes in the tags. Ideally this works on the output of
#   screenHTML, but only because the 'debug' output uses <div>s
#   with dashed outlines to help HTML writers find their oopsies.


# Should be reasonably fast: scans through the HTML using a m''g, which
# is about as fast as anything in perl can be. Stacks the tags (only
# looks at table tags) and checks the structural validity by 
# matching a two-level context descriptor (stack . tag) against
# an RE describing valid contexts. (again, perl and RE => faster than
# a bunch of ifs or whatever)
sub tableWellFormed {
    my $this = shift;
    my @stack = ();
    for ($_[0] =~ m{<(/?(?:table|tr|th|td|tbody|thead))[\s>]}ig) {
        my $tag = lc $_;
        my $top = @stack ? $stack[-1] : '';

        if (substr($tag, 0, 1) eq '/') {
            # Closing tag. Pop from stack and check that they match.
            return (0, "$top closed with $tag")
              if (pop @stack // '') ne substr($tag, 1);
        } else {
            # Opening tag. Push, and check context is valid.
            push @stack, $tag;
            return (0, "$tag inside $top") 
                if (($top.$tag) !~ /^(table(tr|thead|tbody)?|(tbody|thead)tr|tr(td|th)|(td|th)(table))$/);
        }
    }
    return (0, "Unclosed table elements: " . join ", ", @stack)
        if ($#stack != -1);
    return 1;
}

sub debugTag {
    my ($this, $tag) = @_;
    my $htmltag = $tag;
    $htmltag = "<strong><small>&lt;" . $this->encodeHTML($htmltag) . "&gt;</small></strong>";

    if (substr($tag, 0, 1) ne '/') {
        return $htmltag . "<div style=\"margin-left: 16px; border: dashed 1px grey\">";
    } else {
        return "</div>". $htmltag;
    }
}

sub debugTable {
    my ($this, $error, $html) = @_;
    $html =~ s{<((/?)(table|tr|td|th|thead|tbody)((\s[^>]*)|))>}{$this->debugTag($1)}ige;
    return "<p><strong>Table formatting error: $error</strong></p>".$html;
}

sub screenTable {
    my ($this, $text) = @_;
    my ($valid, $error) = $this->tableWellFormed($text);
    $text = $this->debugTable ($error, $text) if ! $valid;
    return $text;
}

#############################################################################
#	Sub
#		buildTable
#
#	Purpose
# This is a useful little function that forms nice html tables given two array
#   references.  The first is the column labels, the second is an array
#   reference to hash references of data.  Each hash reference should contain
#   a key for each element in the label reference pointing to the value you
#   would like displayed, e.g.:
# $labels = ['name','email];
# $rows = [{'name'=>'Dann Stayskal','email'=>'dann@stayskal.com'},
#          {'name'=>'Jaubert Moniker','email'=>'andy@destructupad.net'}];
#   If a row contains a key not in a label, that data will be discarded.  If a
#   label contains a title with no matching keys, you will have a blank column.
# The third option you can give it is a formatting option - 'nolabels','nodelet',
#   'fullwidth', or any combination of the three (it just regexps it out).
#   The 'nolabels' option will hide the column labels and give the background of
#   the first row of data the color usually reserved for labels.  the 'nodelet'
#   option does the same thing, only it uses the darker version of a table data
#   color and smalls the font.  'fullwidth' and 'fullheight' add 'width=100%'
#   and 'height=100%' (yeah, I know it's not pure html4.01. It renders, though.)
#   to the table tag.
# The fourth option defines the table's "align" attribute; added to help us
#   break away from <center> tags. This can be modified as soon as CSS has a
#   good way to align tables. Possible values: 'left', 'center', 'right';
#   'center' is probably the only one we'll need to use.
# The fifth option defines the data cells' style="vertical-align" attribute.
#   Possible values: 'top', 'middle', 'bottom'. Added because middle-aligned
#  lists in softlink tables are fugly. --alexander

#
# NEW IN VERSION 2! - this now pulls formatting data from CSS:
#   <elem class="title"> and <elem class="data">
sub buildTable
{
	my ($this, $labels,$data,$options,$tablealign,$datavalign) = @_;
	return '<i>no data</i>' unless $data;
	
	$tablealign = "" if not defined($tablealign);
	$datavalign = "" if not defined($datavalign);

	my $borderColor = undef; 
	my $width = ($options=~/fullwidth/) ? 'width="100%"' : '';
	my $tablealignment = ($tablealign eq 'left' || $tablealign eq 'center' || $tablealign eq 'right')
		? ' align="'.$tablealign.'"' : '';
	my $datavalignment = ($datavalign eq 'top' || $datavalign eq 'middle' || $datavalign eq 'bottom')
		? ' valign="'.$datavalign.'"' : '';
	$options=~/class=['"]?(\w+)['"]?/;
	my $class = $1 || '';

	my $str='<table '.$width.' class='.$class.'>';
	
	$str.='<tr>'.join('',map({'<th>'.$_.'</th>'} @$labels))
		.'</tr>' unless $options =~/nolabels/;
	
	foreach my $row (@$data){
		$str.='<tr>';
		foreach my $label (@$labels){
			if( !defined $$row{$label} )
			{
				$$row{$label} = '&nbsp;';
			}
			if (($options =~ /nolabels/)&&($label eq $$labels[0])) {
				$str.='<th'.$datavalignment.'>'.$$row{$label}.'</th>';
			} else {
				$str.='<td'.$datavalignment.'>'.$$row{$label}.'</td>';
			}
		}
		$str.='</tr>';
	}
	
	$str.='</table>';
	return $str;
}

sub repairE2Node
{
  my ($this, $syncnode, $no_order) = @_;

  $this->{db}->getRef($syncnode);
  return "" unless($syncnode && $$syncnode{type}{title} eq "e2node");

  # Set noorder if node's order is locked
  $no_order = 1 if ($syncnode->{orderlock_user});

  my $grp = $$syncnode{group};
  my @wus = ();
  my $linktype = $this->{db}->getId($this->{db}->getNode('parent_node', 'linktype'));
  my $update_group = undef; $update_group = 1 unless $no_order;

  foreach(@$grp)
  {
    my $wu = $this->{db}->getNodeById($_);
    my $reject = undef; $reject = 1 unless $wu && $$wu{type}{title} eq "writeup" && !grep {$$_{node_id} == $$wu{node_id}} @wus;
    $update_group ||= $reject;
    next if $reject;

    my $nt = $this->{db}->getNodeById($$wu{wrtype_writeuptype});
    $$wu{title} = $$syncnode{title}.' ('.$$nt{title}.')';
    $$wu{parent_e2node} = $$syncnode{node_id};

    $this->{db}->updateNode($wu, -1);

    # Get a numeric value to easily sort on -- publishtime as is may not be suitable in perl
    # (date format can vary between MySQL versions/settings)
    $$wu{numtime} = $this->{db}->sqlSelect("publishtime+0", "writeup", "writeup_id = $$wu{node_id}");
    push @wus, $wu;
  
    # make sure there is no left-over draft attachment
    $this->{db}->sqlDelete('links', "from_node=$$wu{node_id} AND linktype=$linktype");
  }

  unless ($no_order)
  {
    my $webby = $this->{db}->getId($this->{db}->getNode("Webster 1913", "user"));
    my $lede = $this->{db}->getId($this->{db}->getNode('lede', 'writeuptype'));
    # Sort with lede-type at the top and Webby writeups at the bottom,
    # secondarily sorting by publish time descending
    my $isWebby = sub {
      return 0 if $_[0]->{wrtype_writeuptype} == $lede;
      return 1 unless $_[0]->{author_user} == $webby;
      return 2;
    };
    @wus = sort { &$isWebby($a) <=> &$isWebby($b) || $$a{numtime} <=> $$b{numtime}} @wus;
  }

  if ($update_group)
  {
    # condition avoids infinite recursion through updateNode ...
    $this->{db}->replaceNodegroup($syncnode, \@wus, -1);
    $this->{db}->updateNode($syncnode, -1); # ... but is this necessary?
  }

  return 1;
}

#############################################################################
#   Sub
#       urlGen
#
#   Purpose
#       Generates URLs. Old code calls this directly, but this should
#       not be necessary anymore. Prefer linkNode instead.
#
#   Parameters
#
#       $REF - hashref parameters for the URL like viewcode, etc.
#
#       noquotes - in case you don't want quotes around the URL.
#
#       $NODE - hashref of the node linking to.

sub urlGen {
  my ($this, $REF, $noquotes, $NODE) = @_;

  $noquotes = "" unless defined($noquotes);

  my $str = "";
  $str .= '"' unless $noquotes;

  if($NODE){
    $str .= $this->urlGenNoParams($NODE,1);
  }
  #Preserve backwards-compatibility
  else{
    if($$REF{node}){
      my $nodetype = $$REF{type} || $$REF{nodetype};
      if($nodetype){
        $str .= "/node/$nodetype/".$this->rewriteCleanEscape($$REF{node});
      }
      else{
        $str .= "/title/".$this->rewriteCleanEscape($$REF{node});
      }
    }
    elsif($$REF{node_id} && $$REF{node_id} =~ /^\d+$/){
      $str .= "/node/$$REF{node_id}";
    }
    else{ $str .= "/"; }
  }

  delete $$REF{node_id};
  delete $$REF{node};
  delete $$REF{nodetype};
  delete $$REF{type};
  delete $$REF{lastnode_id} if defined $$REF{lastnode_id} && $$REF{lastnode_id} =~ /^0$|^$/;
  my $anchor = '';
  $anchor = '#'.$$REF{'#'} if $$REF{'#'};
  delete $$REF{'#'};

  #Our mod_rewrite rules can now handle this properly
  my $quamp = '?';

  # Cycle through all the keys of the hashref for node_id, etc.
  foreach my $key (keys %$REF) {
    my $value = "";
    $value = _uri_escape_e2($$REF{$key}) if defined $$REF{$key};
    $str .= $quamp . _uri_escape_e2($key) .'='. $value;
    $quamp = $noquotes eq 'no escape' ? '&' : '&amp;' ;
  }

  $str .= $anchor if $anchor;
  $str .= '"' unless $noquotes;
  return $str;
}


#############################################################################
# Sub
#  linkNode
#
# Purpose
#  Generates an HTML hyperlink.
#
# Parameters
#  $NODE   - A node hashref or id of the node that we want to link to.
#  $title  - A string with the text to display in the anchor text.
#  $PARAMS - A hashref with any optional CGI params.
#
# Returns
#  The HTML for linking to the node, with CGI params.
#
sub linkNode {
  my ($this, $NODE, $title, $PARAMS) = @_;

  return "" if not defined($NODE);
  return "" if not ref($NODE) and $NODE =~ /\D/;
  $NODE = $this->{db}->getNodeById($NODE, 'light') unless ref $NODE;

  $title ||= $$NODE{title};
  $title = "" if not defined($title);
  my $tags = "";

  #any params that have a "-" preceding 
  #get added to the anchor tag rather than the URL
  foreach my $key (keys %$PARAMS) {

    next unless ($key =~ /^-/);
    my $pr = substr $key, 1;
    $tags .= " $pr=\"$$PARAMS{$key}\"";
    delete $$PARAMS{$key};

  }

  my $exist_params = (keys(%$PARAMS) > 0);

  return
       "<a href="
      . ($exist_params ? $this->urlGen($PARAMS,0,$NODE) : $this->urlGenNoParams($NODE) )
      . $tags . ">$title</a>";
}


#############################################################################
sub linkNodeTitle {
  my ($this, $nodename, $lastnode, $escapeTags) = @_;
  my ($title, $linktitle, $linkAnchor, $href) = ('', '', '', '/');
  $nodename = "" if not defined($nodename);
  ($nodename, $title) = split /\s*[|\]]+/, $nodename;
  $title = "" if not defined($title);

  $nodename = "" if not defined($nodename);
  $title = $nodename if $title =~ m/^\s*$/;
  $nodename =~ s/\s+/ /gs;

  my $str = "";
  my ($tip, $isNode);

  #If we figure out a clever way to find the nodeshells, we should fix
  #this variable.
  $isNode = 1;

  #A direct link draws near! Command?
  $nodename = "" if not defined($nodename);
  if($nodename =~ /\[/){ # usually no anchor: check *if* before seeing *what* for performance
    my $anchor ;
    ($tip,$anchor) = split /\s*[[\]]/, $nodename;
    $title = $tip if $title eq $nodename ;

    $nodename = $tip;
    $tip =~ s/"/&quot;/g;
    $nodename = $this->rewriteCleanEscape($nodename);
    $anchor = $this->rewriteCleanEscape($anchor);

    if($escapeTags){
      $title =~ s/</\&lt\;/g;
      $title =~ s/>/\&gt\;/g;
      $tip =~ s/</\&lt\;/g;
      $tip =~ s/>/\&gt\;/g;
    }

    my ($nodetype,$user) = split /\bby\b/, $anchor;
    $nodetype ||= "";
    $user ||= "";
    $nodetype =~ s/^\s*|^\+|\s*$|\+$//g;
    $user =~ s/\+/ /g;
    $user =~ s/^\s*|^\+|\s*$|\+$//g;
    $linktitle = $tip;

    #Aha, trying to link to a discussion post
    if($nodetype =~ /^\d+$/){

      $href = "/node/debate/$nodename";
      $linkAnchor = "#debatecomment_$nodetype";

    } else {

      $nodetype = "node" unless $this->{db}->getType($nodetype);
      #Perhaps direct link to a writeup instead?
      if (grep {/^$nodetype$/ } ("","e2node","node","writeup","draft") ){

        #Anchors are case-sensitive, need to get the exact username.
        $user = $this->{db}->getNode($user,"user");
        my $authorid = ($user? "?author_id=$$user{node_id}" : "");
        $user = ($user? $$user{title} : "");

        $href = "/title/$nodename$authorid";
        $linkAnchor = "#$user";

      }

      #Else, direct link to nodetype. Let's hope the users know what
      #they're doing.
      else {
        $href = ($nodetype eq "user" ? "/" : "/node/") ."$nodetype/$nodename";
      }

    }
  }

  #Plain ol' link, no direct linking.
  else {
    if($escapeTags){
      $title =~ s/</\&lt\;/g;
      $title =~ s/>/\&gt\;/g;
      $nodename =~ s/</\&lt\;/g;
      $nodename =~ s/>/\&gt\;/g;
    }
    $tip = $nodename;
    $tip = "" unless defined($nodename);
    $tip =~ s/"/''/g;

    $linktitle = $tip;
    $href = "/title/" .$this->rewriteCleanEscape($nodename);
  }

  $title = "" if not defined($title);
  $this->{db}->getRef($lastnode);
  my $lastnodeQuery = "";
  $lastnodeQuery = "?lastnode_id=$$lastnode{node_id}" if $lastnode && UNIVERSAL::isa($lastnode,'HASH');
  $str .= "<a href=\"$href$lastnodeQuery$linkAnchor\" title=\"$linktitle\" "
          .( $isNode ? "class='populated'" : "class='unpopulated'")
         ." >$title</a>";

  return $str;
}

sub getELogName
{
  my ($this) = @_;
  my $basedir = $this->{conf}->logdirectory;
  my $thistime = [gmtime()];
  my $datestr = $thistime->[5]+1900;
  $datestr .= sprintf("%02d",$thistime->[4]+1);
  $datestr .= sprintf("%02d",$thistime->[3]);
  $datestr .= sprintf("%02d",$thistime->[2]);

  return "$basedir/e2app.$datestr.log";
}

#############################################################################
#	Sub
#		printLog
#
#	Purpose
#		Debugging utiltiy that will write the given string to the everything
#		log (aka "elog").  Each entry is prefixed with the time and date
#		to make for easy debugging.
#
#	Parameters
#		entry - the string to print to the log.  No ending carriage return
#			is needed.
#
sub printLog
{
  my ($this, $entry) = @_;

  return $this->genericLog($this->getELogName(), $entry);
}

sub devLog
{
  my ($this, $entry) = @_;

  if($this->inDevEnvironment)
  {
    my $callerinfo = [caller()];

    # Check to see if this is a convenience call to the delegation method in Everything::Globals
    if($callerinfo->[0] eq "Moose::Meta::Method::Delegation")
    {
      $callerinfo = [caller(2)];
    }

    if($callerinfo->[0] =~ /^Eval::Closure::Sandbox/)
    {
      $callerinfo = [caller(1)];
    }

    my $logfile = $ENV{E2_DEV_LOG} || "/tmp/development.log";
    return $this->genericLog($logfile, join(":",$callerinfo->[0],$callerinfo->[2])." - ".$entry);
  }
  return;
}

sub genericLog
{
  my ($this, $log, $entry) = @_;
  my $time = $this->getTime();
  $entry = "" if not defined $entry;
        
  # prefix the date a time on the log entry.
  $entry = "$time: $entry\n";
 
  my $elog;
  if(open($elog, ">>",$log))
  { 
    print $elog $entry;
    close($elog);
  }else{
    die "Could not open log: '$log': '$!'";
  }

  return 1;
}

#############################################################################
#	Sub
#		getTime
#
#	Purpose
#		Quickie function to get a date and time string in a nice format.
#
sub getTime
{
  my $dt = DateTime->now();
  return $dt->strftime("%a %b %d %R%p");
}

sub commonLogLine
{
  my ($this, $line) = @_;
  chomp $line;
  my $cmd = $0;
  $cmd =~ s/.*\/(.*)/$1/g;
  return "[".localtime()."][$$][$cmd] $line\n";
}

#############################################################################
#	
sub getCallStack
{
  my ($this, $neglect) = @_;
  my @callStack = ();
  $neglect = 2 if not defined $neglect;

  my ($package, $file, $line, $subname, $hashargs);
  my $i = 0;

  while(($package, $file, $line, $subname, $hashargs) = caller($i++))
  {
    # We unshift it so that we can use "pop" to get them in the
    # desired order.
    unshift @callStack, "$file:$line:$subname";
  }

  # Get rid of this function and other callers that are part of the reporting.
  # We don't need to see "getCallStack" in the stack.
  while ($neglect--) { pop @callStack; }

  return @callStack;
}

#############################################################################
#	Sub
#		dumpCallStack
#
#	Purpose
#		Debugging utility.  Calling this function will print the current
#		call stack to stdout.  Its useful to see where a function is
#		being called from.
#
sub dumpCallStack
{
  my ($this) = @_;
  my @callStack = ();
  my $func = undef;

  @callStack = $this->getCallStack();
	
  # Pop this function off the stack.  We don't need to see "dumpCallStack"
  # in the stack output.
  pop @callStack;
	
  print "*** Start Call Stack ***\n";
  while($func = pop @callStack)
  {
    print "$func\n";
  }

  print "*** End Call Stack ***\n";
  return;
}

sub pagetitle
{
  my ($this, $node) = @_;
  my $pagetitle = $node->{title};

  if($node->{type}->{title} eq "writeup")
  {
    my $author = $this->{db}->getNodeById($node->{author_user});
    if($author)
    {
      $pagetitle.=" by $$author{title}";
    }
  }
  return $pagetitle;
}

sub basehref
{
  my ($this) = @_;

  # Don't generate base href in development - it breaks relative URLs
  # when accessing via localhost vs development.everything2.com
  return if !$this->{conf}->is_production;

  if ($ENV{HTTP_HOST} !~ /^m\.everything2/i)
  {
    return ($this->is_tls()?('https'):('http')).'://'.$this->{conf}->canonical_web_server;
  }
}

#############################################################################
sub parseLinks {
       my ($this, $text, $node, $escapeTags) = @_;

       #Pipelinked external links, if no anchor text in the pipelink,
       #fill the anchor text with the "[link]" text.

       return "" unless defined($text);

       # Links are made from text only: brackets inside a tag (in an attribute value, say) are
       # written as entities first, so they stay as they are. A link may still span tags, as a
       # pipelink's display does with [node|<abbr title="...">text</abbr>].
       $text =~ s{(<[A-Za-z/](?:[^<>"']|"[^"]*"|'[^']*')*>)}{ $1 =~ s/\[/&#91;/gr =~ s/\]/&#93;/gr }ge;

       $text =~ s!\[                         #Open bracket
                  \s*(https?://[^\]\|\[<>"]+) #The URL to match
                  \|\s*                      #The pipe
                  ([^\]\|\[]+)?              #The possible anchor text
                  \]                         #Close bracket

                 !"<a href=\"$1\" rel=\"nofollow\" class=\"externalLink\">"

                   .(defined $2 ? $2 : "&#91;link&#93;")   #If no anchor text, use "[link]"
                     ."</a>";
                 !gesx;

       #External links without piping, show the link itself as the
       #anchor text.
       $text =~ s!
                \[
                 \s*(https?://[^\]\|\[<>"]+)
                 \]
                 !<a href="$1" rel="nofollow" class="externalLink">$1</a>!gsx;

       #Ordinary internal e2 links.
       $text =~ s!\[([^[\]]*(?:\[[^\]|]*[\]|][^[\]]*)?)]!$this->linkNodeTitle($1, $node,$escapeTags)!egs;
	   # [^\[\]]+ any text in square brackets
	   # ((?:\[[^\]|]* '[' then optionally: nodetype/author also in square brackets
	   # [\]|] tolerate forgetting either closing ']' or pipe
	   # [^[\]]*) then any more text in the brackets
       return $text;
}

sub getRandomNodesMany {
  my ($this, $count) = @_;

  $count = 1 if not defined($count);
  $count = int($count);
  $count = 20 if ($count > 20);

  # Get total count of eligible nodes (cached for 5 minutes to avoid repeated COUNT queries)
  my $cache_key = 'random_nodes_total_count';
  my $total_count;

  # Only use cache if it's available
  if ($this->{cache}) {
    $total_count = $this->{cache}->get($cache_key);
  }

  unless (defined $total_count) {
    my ($count_result) = $this->{db}->sqlSelect(
      "COUNT(*)",
      "e2node",
      "exists(select 1 from nodegroup where nodegroup_id=e2node_id)"
    );
    $total_count = $count_result || 0;

    # Only cache if cache is available
    if ($this->{cache}) {
      $this->{cache}->set($cache_key, $total_count, 300); # Cache for 5 minutes
    }
  }

  return [] if $total_count == 0;

  # Select truly random individual nodes by picking random offsets for each
  # This avoids the problem of sequential nodes being thematically related
  my $response = [];
  my %seen_ids;  # Track seen node IDs to avoid duplicates

  for (my $i = 0; $i < $count; $i++) {
    # Try up to 3 times to find a unique node
    for (my $attempt = 0; $attempt < 3; $attempt++) {
      my $offset = int(rand($total_count));

      my $node_id = $this->{db}->sqlSelect(
        "e2node_id",
        "e2node",
        "exists(select 1 from nodegroup where nodegroup_id=e2node_id) LIMIT 1 OFFSET $offset"
      );

      next unless $node_id;
      next if $seen_ids{$node_id};  # Skip if already selected

      my $n = $this->{db}->getNodeById($node_id);
      if (defined($n)) {
        push @$response, $n;
        $seen_ids{$node_id} = 1;
        last;  # Found a unique node, move to next
      }
    }
  }

  return $response;
}

sub zen_wrap_nodelet {
  my ($this, $title, $nodelet_stuff) = @_;
  my $id = lc($title);
  $id =~ s/\W//g;

  # Handled by React
  if($nodelet_stuff eq "")
  {
    return qq|<div class='nodelet' id='$id'></div>|;
  }else{
    return qq|<div class='nodelet' id='$id'><h2 class="nodelet_title">$title</h2><div class='nodelet_content'>$nodelet_stuff</div></div>|;
  }
}

sub fetch_weblog {
  my ($this, $weblog, $number, $offset) = @_;

    $weblog = $this->{db}->getNodeById($weblog);
    return unless $weblog;

    $number ||= 5;
    $offset ||= 0;

    my $csr = $this->{db}->sqlSelectMany(
    'weblog_id, to_node, linkedby_user, linkedtime' ,
    'weblog' ,
    "weblog_id=$weblog->{node_id} AND removedby_user=0" ,
    "ORDER BY linkedtime DESC LIMIT $number OFFSET $offset" ) ;

    return $csr->fetchall_arrayref({});
}

sub add_notification {
  my ($this, $notification_id, $user_id, $args) = @_;

  # get notification id if we were passed a name:
  $notification_id = $this->{db}->getNode($notification_id, 'notification')->{node_id} if $notification_id =~ /\D/;

  $user_id ||= $notification_id;

  # turn args to string if we were passed a hashref:
  $args = to_json($args) if(UNIVERSAL::isa($args,'HASH'));

  $this->{db}->sqlInsert(
    'notified', {
      notification_id => $notification_id,
      user_id => $user_id,
      args => $args,
      -notified_time => 'now()'
    });

  return 1;
}

# Notify usergroup members of a new discussion (the per-member "newdiscussion"
# notification). Called from Everything::API::debatecomments so it no longer
# depends on the debate_create maintenance hook -- that hook decided API-vs-form
# via !$query, which is unreliable under PSGI (a request always carries a CGI
# object), so it sent to an empty/wrong usergroup and silently notified nobody.
# Skips the creator and anyone who hasn't opted in. Returns the count sent.
sub notify_new_discussion {
  my ($this, $creator_id, $ug_id, $debate_id) = @_;
  my $db = $this->{db};
  my $notif = $db->getNode('newdiscussion', 'notification') or return 0;

  my $notify_ug = $ug_id;
  $notify_ug = 829913 if $notify_ug == 114;   # notify e2gods, not gods

  my $sent = 0;
  for my $uid (split ',', ($this->usergroupToUserIds($notify_ug) // '')) {
    next if $uid == $creator_id;
    my $member = $db->getNodeById($uid) or next;
    my $mvars  = $this->getVars($member) or next;
    next unless $mvars->{settings};
    my $parsed = eval { from_json($mvars->{settings}) };
    next unless ref($parsed) eq 'HASH' && ref($parsed->{notifications}) eq 'HASH';
    next unless $parsed->{notifications}{ $notif->{node_id} };
    # The newdiscussion notification delegation (render + _is_valid) reads
    # $args->{node_id}; the legacy hook wrote 'debate_id', so the notification was
    # always judged invalid and never displayed. Write node_id.
    $this->add_notification($notif->{node_id}, $uid, {
      node_id => $debate_id, uid => $creator_id, gid => $ug_id,
    });
    $sent++;
  }
  return $sent;
}

# Notify usergroup members of a new reply in one of their discussions (the per-member
# "newcomment" notification, #4661). Called from Everything::API::debatecomments after the
# reply is created. The old debatecomment_create maintenance hook never delivered it: it
# read the member's notification prefs into a hash from a hashref (never matched), and
# wrote args the newcomment renderer/validity check don't read. Skips the replier and
# anyone who hasn't opted in. Returns the count sent.
sub notify_new_comment {
  my ($this, $replier_id, $comment_id) = @_;
  my $db = $this->{db};
  my $notif   = $db->getNode('newcomment', 'notification') or return 0;
  my $comment = $db->getNodeById($comment_id) or return 0;
  my $ug_id   = $comment->{restricted} or return 0;

  my $sent = 0;
  for my $uid (split ',', ($this->usergroupToUserIds($ug_id) // '')) {
    next if $uid == $replier_id;
    my $member = $db->getNodeById($uid) or next;
    my $mvars  = $this->getVars($member) or next;
    next unless $mvars->{settings};
    my $parsed = eval { from_json($mvars->{settings}) };
    next unless ref($parsed) eq 'HASH' && ref($parsed->{notifications}) eq 'HASH';
    next unless $parsed->{notifications}{ $notif->{node_id} };
    # node_id (the reply) is what the newcomment validity check reads; uid + root are
    # what the renderer shows.
    $this->add_notification($notif->{node_id}, $uid, {
      node_id => int($comment_id),
      uid     => int($replier_id),
      root    => int($comment->{root_debatecomment} || 0),
    });
    $sent++;
  }
  return $sent;
}

# Screen a user's notelet (the legacy screenNotelet htmlcode; #4358). Reads
# $vars->{noteletRaw}/{personalRaw}, length-limits by user level, strips comments
# (unless noteletKeepComments) and <script> tags, then writes the result to
# $vars->{noteletScreened} (or deletes it when empty). Mutates $vars in place.
sub screen_notelet {
  my ($this, $user, $vars) = @_;

  my $work = $vars->{noteletRaw} || $vars->{personalRaw};
  delete $vars->{personalRaw};

  unless ($vars->{noteletKeepComments}) {
    $work =~ s/<!--.*?-->//gs;
  }

  # length is limited based on level
  my $maxLen = ($this->getLevel($user) || 0) * 100;
  $maxLen = 1000 if $maxLen > 1000;
  $maxLen = 500  if $maxLen < 500;

  # power has its privileges
  if ($this->isAdmin($user)) {
    $maxLen = 32768;
  } elsif ($this->isEditor($user)) {
    $maxLen += 100;
  } elsif ($this->isDeveloper($user)) {
    $maxLen = 16384;   # 16k ought to be enough for everyone --[Swap]
  }

  $work = substr($work, 0, $maxLen) if length($work) > $maxLen;

  # an unclosed comment would otherwise block later editing (N-Wing, 2003)
  if ($work =~ /^(.*)<!--(.+?)$/s) {
    my ($pre, $post) = ($1, $2);
    $work = $pre . '<code>&lt;!--</code>' . $post if $post !~ /-->/s;
  }

  delete $vars->{personalScreened};   # old way

  # strip <script> so user scripts can't break React pages
  $work =~ s/<script[^>]*>.*?<\/script>//gis;
  $work =~ s/<script[^>]*>//gis;
  $work =~ s/<\/script>//gis;

  if (length($work)) {
    $vars->{noteletScreened} = $work;
  } else {
    delete $vars->{noteletScreened};
  }
  return;
}

# Render writeup nodes as Atom <entry> elements (the legacy atomiseNode htmlcode;
# #4358), used by the atom-feed pages. $input is a node_id, an arrayref of ids/
# nodes, or a DBI cursor; $length truncates doctext (default 1024). $lastnode_id
# is the link-parser context -- the feed pages never carry one (their page node is
# the feed ticker, not a writeup/e2node, so the legacy isGuest/$NODE gate always
# yielded undef here), so it defaults to undef.
sub atomise_node {
  my ($this, $input, $length, $lastnode_id) = @_;
  my $db = $this->{db};
  $length ||= 1024;

  my $host = $ENV{HTTP_HOST} || $this->{conf}->canonical_web_server || 'everything2.com';
  $host = "http://$host";

  my $atominfo = sub {
    my $N = shift;
    my $url = $host . $this->urlGen({}, 'noQuotes', $N);
    my $author = $db->getNodeById($$N{author_user});
    my $authorurl = $host . $this->urlGenNoParams($author, 'no quotes');
    my $timestamp = $$N{publishtime} || $$N{createtime};
    $timestamp =~ /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$/;
    $timestamp = sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ', $1, $2, $3, $4, $5, $6);

    $url = $this->encodeHTML($url);
    return '<title>' . $this->encodeHTML($$N{title}) . '</title>' .
      '<link rel="alternate" type="text/html" href="' . $url . '"/>' .
      '<id>' . $url . '</id>' .
      '<author>' .
      '<name>' . $this->encodeHTML($$author{title}) . '</name>' .
      '<uri>' . $this->encodeHTML($authorurl) . '</uri>' .
      '</author>' .
      '<published>' . $timestamp . '</published>' .
      '<updated>' . $timestamp . '</updated>';
  };

  my @input = ($input);
  if (ref $input eq 'ARRAY') {
    @input = @$input;
  } elsif (ref($input) =~ /DBI/) {
    @input = @{ $input->fetchall_arrayref({}) };
  }
  $db->getRef(@input);
  @input = grep { ref } @input;   # leave out any that have been deleted (#4848)
  return '' unless @input;

  my $showanyway = 96;   # too few bytes to bother truncating
  my $HTML = $this->getVars($db->getNode('approved HTML tags', 'setting'));

  my $str = '';
  foreach my $N (@input) {
    my $text = $this->breakTags($$N{doctext});

    my $dots = '';
    if ($length && length($text) > $length + $showanyway) {
      $text = substr($text, 0, $length);
      $text =~ s/\[[^\]]*$//;   # broken links
      $text =~ s/\s+\w*$//;     # broken words
      $dots = '&hellip;';
    }

    $text = $this->screenTable($text) if $lastnode_id;
    $text = $this->parseLinks($this->htmlScreen($text, $HTML), $lastnode_id);
    $text =~ s/<a .*?(href=".*?").*?>/<a $1>/sg;   # kill onmouseup etc

    $str .= '<entry>' . $atominfo->($N) . "\n"
      . '<content type="html">' . $this->encodeHTML($text . $dots) . '</content>' . "\n"
      . '</entry>';
  }
  return $str;
}

# Build a user's "New Writeups" Atom feed (the legacy userAtomFeed htmlcode;
# #4358). Returns the full <feed> XML, or undef when the user has no writeups.
sub user_atom_feed {
  my ($this, $foruser) = @_;
  return unless $foruser;
  my $db = $this->{db};

  $foruser =~ s/&#39;/'/g;
  my $u = $db->getNode($foruser, 'user');
  return unless $u;

  my $name  = $this->encodeHTML($$u{title});
  my $param = $this->encodeHTML(_uri_escape_e2($$u{title}));

  my $csr = $db->sqlSelectMany('node.node_id, publishtime',
    'node JOIN writeup on node_id=writeup_id',
    'author_user=' . $db->getId($u) . ' order by publishtime desc limit 6');

  my $row = $csr->fetchrow_hashref;
  return unless $row;

  my $str = "<?xml version=\"1.0\" encoding=\"UTF-8\" ?>\n";
  $str .= "<feed xmlns=\"http://www.w3.org/2005/Atom\" xml:base=\"http://everything2.com/\">\n";
  $str .= "    <title>" . $name . "'s New Writeups</title>\n";
  $str .= "    <link rel=\"alternate\" type=\"text/html\" href=\"http://everything2.com/index.pl?node=Everything%20User%20Search&amp;usersearch=" . $param . "\" />\n";
  $str .= "    <link rel=\"self\" type=\"application/atom+xml\" href=\"?node=New%20Writeups%20Atom%20Feed&amp;type=ticker&amp;foruser=" . $param . "\" />\n";
  $str .= "    <id>http://everything2.com/?node=New%20Writeups%20Atom%20Feed&amp;foruser=" . $param . "</id>\n";

  my $timestamp = $$row{publishtime};
  $timestamp =~ /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$/;
  $timestamp = sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ', $1, $2, $3, $4, $5, $6);
  $str .= "    <updated>$timestamp</updated>\n";

  do {
    $str .= $this->atomise_node($$row{node_id});
  } while ($row = $csr->fetchrow_hashref);

  $str .= "</feed>\n";
  return $str;
}

# Attach a nodenote to a node (the legacy addNodenote htmlcode; #4354). $notefor
# is a node or node_id, $notetext the note body, $user the optional noter (node
# or id). Prefixes the note with a user link + notifies the noter when present.
# Returns the new nodenote_id.
sub add_nodenote {
  my ($this, $notefor, $notetext, $user) = @_;
  my $db = $this->{db};

  $db->getRef($user) if defined $user && !ref $user;
  $notefor = $db->getId($notefor);

  if ($user) {
    $notetext = "[$user->{title}\[user]]: $notetext";
    $user = $user->{user_id};
  }
  $user ||= 0;

  $db->sqlInsert('nodenote', {
    nodenote_nodeid => $notefor,
    noter_user      => $user,
    notetext        => $notetext,
  });

  my $nodenote_id = $db->{dbh}->last_insert_id(undef, undef, qw(nodenote nodenote_id)) || 0;

  $this->add_notification('nodenote', 0, {
    node_noter  => $user,
    node_id     => $notefor,
    nodenote_id => $nodenote_id,
  }) if $user;

  return $nodenote_id;
}

# How much of a writeup or draft a reader would see: its length without markup,
# comments and surrounding or repeated whitespace. 0 = blank, whatever tags it holds.
sub visible_text_length {
  my ($this, $html) = @_;
  my $text = $html // '';
  $text =~ s/<!--.*?-->//gs;
  $text =~ s/<[^>]*>//g;
  $text =~ s/&nbsp;|&#160;|&#xa0;|\x{A0}/ /gi;
  $text =~ s/\s+/ /g;
  $text =~ s/^ | $//g;
  return length $text;
}

# Has this draft been out in the world before? One that was voted on as a writeup, or came back
# from Node Heaven, isn't news: publishing it again is hidden from New Writeups by default.
sub draft_was_published {
  my ($this, $draft_id) = @_;
  my $db = $this->{db};
  $draft_id = int($draft_id || 0) or return 0;

  return 1 if $db->sqlSelect('vote_id', 'vote', "vote_id=$draft_id", 'LIMIT 1');
  my $first_note = $db->sqlSelect('LEFT(notetext, 25)', 'nodenote',
    "nodenote_nodeid=$draft_id AND noter_user=0", 'ORDER BY timestamp, nodenote_id LIMIT 1');
  return ($first_note // '') eq 'Restored from Node Heaven' ? 1 : 0;
}

# The e2node a draft is attached to (the parent_node link), or one it should be attached to.
# A draft has at most one. Passing nothing for the e2node detaches it.
sub attach_draft {
  my ($this, $draft_id, $e2node_id) = @_;
  my $db = $this->{db};
  my $linktype = $db->getId($db->getNode('parent_node', 'linktype')) or return 0;
  $draft_id = int($draft_id);

  $db->sqlDelete('links', "from_node=$draft_id AND linktype=$linktype");
  return 1 unless $e2node_id;
  return $db->sqlInsert('links', {
    from_node => $draft_id, to_node => int($e2node_id), linktype => $linktype,
  });
}

# The accounts a user may publish a writeup AS (ceding authorship), migrated from
# the canpublishas htmlcode (#4354). Level-1+ non-guests may publish as 'everyone'
# (anonymous) and 'Virgil' (if approved in the e2docs usergroup); editors may also
# publish as the system bots Webster 1913 / EDB / Klaproth / Cool Man Eddie.
# Returns an arrayref of { title, node_id }, 'everyone' first then alphabetical --
# the publish-as picker is populated from this, and can_publish_as() gates it.
sub publishas_accounts {
  my ($this, $user) = @_;
  my $db = $this->{db};
  return [] unless $user && !$this->isGuest($user) && $this->getLevel($user) >= 1;

  # value 1 => allowed for anyone who has the entry; a string => a usergroup the
  # user must be approved in. The bot entries are only present for editors.
  my %accounts = (everyone => 1, Virgil => 'e2docs');
  @accounts{ ('Webster 1913', 'EDB', 'Klaproth', 'Cool Man Eddie') } = (1) x 4
    if $this->isEditor($user);

  my @out;
  for my $name (sort { $a eq 'everyone' ? -1 : $b eq 'everyone' ? 1 : lc($a) cmp lc($b) }
                keys %accounts) {
    my $ok = ($accounts{$name} eq '1');
    unless ($ok) {
      my $grp = $db->getNode($accounts{$name}, 'usergroup');
      $ok = $grp && $db->isApproved($user, $grp);
    }
    next unless $ok;
    my $acct = $db->getNode($name, 'user') or next;
    push @out, { title => $name, node_id => $acct->{node_id} };
  }
  return \@out;
}

# Whether $user may publish a writeup as the account titled $target. Returns the
# target's node_id (truthy) when allowed, 0 otherwise -- so callers can both gate
# and resolve in one call.
sub can_publish_as {
  my ($this, $user, $target) = @_;
  return 0 unless defined $target && length $target;
  for my $a (@{ $this->publishas_accounts($user) }) {
    return $a->{node_id} if $a->{title} eq $target;
  }
  return 0;
}

# Post-publish finishers for a freshly published writeup. Ported from the legacy
# publishwriteup htmlcode so the React publish path (Everything::API::drafts
# publish_draft) stays at parity (#4314):
#   1. notify users who have this author as a favorite (and enabled the pref)
#   2. send the newbie-writeup notification on the author's first writeup or a
#      young (< 14 day) account
#   3. run writeup achievement checks
# $author is the author user hashref (NODEDATA); $writeup_id the new writeup id.
# NB: producer args follow the *current* notification renderer/validity
# convention (node_id + author for display; writeup_id + publish_time for the
# newbie validity check) -- the stale legacy producer used writeup_id/author_id,
# which the refactored renderers + *_is_valid checks no longer read, so the
# legacy favorite/newbie notifications were effectively suppressed.
sub finalize_published_writeup {
  my ($this, $author, $writeup_id) = @_;
  my $db = $this->{db};
  my $author_id = $author->{user_id} || $author->{node_id};
  return unless $author_id && $writeup_id;

  my $writeup = $db->getNodeById($writeup_id);

  # 1. Favorite-author notifications
  my $fav_notif = $db->getNode('favorite', 'notification');
  my $fav_link  = $db->getNode('favorite', 'linktype');
  if ($fav_notif && $fav_link) {
    my $fav_notif_id = $fav_notif->{node_id};
    my $faves = $db->sqlSelectMany('from_node', 'links',
      "to_node=$author_id AND linktype=$fav_link->{node_id}");
    while (my $f = $faves->fetchrow_hashref) {
      my $favuser = $db->getNodeById($f->{from_node}) or next;
      my $fvars = $this->getVars($favuser);
      next unless $fvars && $fvars->{settings};
      my $settings = eval { from_json($fvars->{settings}) };
      next unless $settings && ref($settings->{notifications}) eq 'HASH'
        && $settings->{notifications}{$fav_notif_id};
      $this->add_notification($fav_notif_id, $f->{from_node},
        { node_id => $writeup_id, favorite_author => $author_id });
    }
  }

  # 2. Newbie-writeup notification (first writeup, or account < 14 days old)
  my $writeup_type = $db->getType('writeup');
  my $wherestr = 'type_nodetype=' . $writeup_type->{node_id} . " AND author_user=$author_id";
  my $maint = $this->getMaintenanceNodesForUser($author_id) || [];
  $wherestr .= ' AND node_id NOT IN (' . join(', ', @$maint) . ')' if @$maint;
  my $wu_count = int($db->sqlSelect('count(*)', 'node', $wherestr) || 0);
  my $age_days = $db->sqlSelect('TIMESTAMPDIFF(DAY, createtime, NOW())', 'node', "node_id=$author_id");
  my $is_young = (defined $age_days && $age_days >= 0 && $age_days < 14) ? 1 : 0;

  if ($wu_count == 1 || $is_young) {
    $this->add_notification('newbiewriteup', undef, {
      node_id      => $writeup_id,
      author       => $author->{title},
      writeup_id   => $writeup_id,
      author_id    => $author_id,
      publish_time => ($writeup ? $writeup->{publishtime} : undef),
    });
  }

  # 3. Writeup achievements, and experience for the publish XP
  $this->check_achievements($author_id, 'writeup', 'experience');
  return;
}

# Unpublish a writeup: convert it back to a draft and tear down its e2node ties,
# new-writeup/publish/category rows, then notify + node-note the author and dock
# their XP/writeup count (unless the parent is a maintenance node). The legacy
# unpublishwriteup htmlcode (#4354). $user is the acting user (hashref), $wu the
# writeup (node or id), $reason a short string (blanked / parent node deleted /
# (nuked) / ...). Returns 1 on success, 0/undef if it couldn't unpublish.
sub unpublish_writeup {
  my ($this, $user, $wu, $reason) = @_;
  my $db = $this->{db};

  $db->getRef($wu);
  return unless $wu and $wu->{type}{title} eq 'writeup';
  return unless $user->{node_id} == $wu->{author_user} or $this->isEditor($user);

  my $id = $wu->{node_id};
  my ($title, $noexp) = ($wu->{title}, 0);

  my $E2NODE = $db->getNodeById($wu->{parent_e2node});
  if ($E2NODE) {
    $noexp = $this->isMaintenanceNode($E2NODE);
    $title = $E2NODE->{title};
  } elsif ($title =~ / \((\w+)\)$/ and $db->getNode($1, 'writeuptype')) {
    $title =~ s/ \((\w+)\)$//;
  }

  my $draftType = $db->getType('draft');
  return 0 unless $db->sqlUpdate('node, draft', {
    type_nodetype      => $draftType->{node_id},
    title              => $title,
    publication_status => $db->getId($db->getNode('removed', 'publication_status')),
  }, "node_id=$id AND draft_id=$id");

  $wu->{title}         = $title;   # save possible fiddling elsewhere (e.g. [remove])
  $wu->{type}          = $draftType;
  $wu->{type_nodetype} = $draftType->{node_id};
  delete $wu->{wrtype_writeuptype};

  $db->sqlDelete('writeup', "writeup_id=$id");
  $db->removeFromNodegroup($E2NODE, $wu, -1) if $E2NODE;

  $db->{cache}->incrementGlobalVersion($wu);  # tell other processes this changed
  $db->{cache}->removeNode($wu);              # and it's in the wrong typecache now

  $db->sqlDelete('newwriteup', "node_id=$id");
  $this->updateNewWriteups();

  $db->sqlDelete('publish', "publish_id=$id");
  $db->sqlDelete('links',
    "to_node=$id OR from_node=$id AND linktype=" . $db->getId($db->getNode('category', 'linktype')));

  my ($remover, $notification) = (undef, undef);
  my %editor = ();
  if ($user->{node_id} == $wu->{author_user}) {
    $remover = $notification = 'author';
  } else {
    $remover      = "[$user->{title}\[user]]";
    $notification = 'editor';
    %editor       = (editor_id => $user->{user_id});
  }

  $this->add_notification("$notification removed writeup", 0, {
    writeup_id => $wu->{node_id},
    title      => $wu->{title},
    author_id  => $wu->{author_user},
    reason     => $reason,
    %editor,
  });

  $reason = defined($reason) && $reason ? ": $reason" : '';
  $this->add_nodenote($wu, "Removed by $remover$reason");

  my $author = $db->getNodeById($wu->{author_user});
  $this->securityLog(SECLOG_MASSACRE, $user, "[$title] by [$author->{title}] was removed$reason");

  unless ($noexp) {
    $this->adjustExp($wu->{author_user}, -5);

    my $vars = $this->getVars($author);
    $vars->{numwriteups}--;
    $author->{numwriteups} = $vars->{numwriteups};
    Everything::setVars($author, $vars);
    $db->update_node_except_balances($author, -1);
  }

  return 1;
}

# Check a member's achievements and award any they now qualify for. With no types, every
# achievement is checked; otherwise only those types (vote, cool, reputation, experience,
# writeup, karma, usergroup, miscellaneous, user). The rules live in Everything::Achievements.
# Pass { notify => 0 } as the last argument to award without notifying. Returns the node_ids
# newly awarded.
sub check_achievements {
  my ($this, $user_id, @types) = @_;
  my %opts = (@types && ref($types[-1]) eq 'HASH') ? %{ pop @types } : ();
  return Everything::Achievements->check($this, $user_id, %opts, (@types ? (types => \@types) : ()));
}

# True if the member has turned on this notification type in their settings.
sub wants_notification {
  my ($this, $user, $notification_id) = @_;
  my $vars = $this->getVars($user) or return 0;
  return 0 unless $vars->{settings};
  my $settings = eval { from_json($vars->{settings}) };
  return 0 unless ref($settings) eq 'HASH' && ref($settings->{notifications}) eq 'HASH';
  return $settings->{notifications}{$notification_id} ? 1 : 0;
}

sub send_message {
  my ($this, $params) = @_;

  unless(UNIVERSAL::isa($params->{to},'HASH'))
  {
    $params->{to} = $this->{db}->getNodeById($params->{to});
  }

  if(not defined($params->{to}) or ($params->{to}->{type}->{title} ne "user"))
  {
    return {"errors" => 1, "errortext" => "Did not specify a valid user"};
  }

  unless(UNIVERSAL::isa($params->{from}, 'HASH'))
  {
    $params->{from} = $this->{db}->getNodeById($params->{from});
  }

  if(not defined($params->{from}) or ($params->{from}->{type}->{title} ne "user"))
  {
    return {"errors" => 1, "errortext" => "Did not specify a valid sending user"}; 
  }

  my $to = $this->node_by_id($params->{to}->{node_id});
  my $from = $this->node_by_id($params->{from}->{node_id});

  return $to->deliver_message({"from" => $from, "message" => $params->{message}});

}

sub getVars
{
  my ($this, $N) = @_;
  # A blessed Everything::Node keeps its row under NODEDATA, not in its own hash, so read that
  # (as getId does); otherwise every blessed node came back with no vars (#4765).
  $N = $N->NODEDATA if blessed($N) && $N->isa('Everything::Node');
  $this->{db}->getRef($N);
  return if ($N == -1);
  return unless $N;
	
  unless (exists $N->{vars}) {
    $this->printLog("getVars: 'vars' field does not exist for node ".($this->{db}->getId($N) // '(unknown)')." -- perhaps it doesn't join on the settings table?\n");
  }

  my %vars = ();
  return {} unless ($N->{vars});

  %vars = $this->getVarHashFromStringFast($N->{vars});
  return \%vars;
}


# TODO: Process to autoclean messages from deleted users and groups

sub get_messages
{
  my ($this, $user, $limit, $offset, $archive, $for_usergroup_id, $from_user_id) = @_;

  $this->{db}->getRef($user);
  return unless defined($user) and defined($user->{node_id});

  $limit = int($limit // 15);
  $limit ||= 15;
  $limit = 15 if ($limit < 0);
  $limit = 100 if ($limit > 100);

  $offset = int($offset // 0);
  $offset ||= 0;

  $archive = int($archive // 0);

  my $where = "for_user=$user->{node_id} AND archive=$archive";

  # Filter by usergroup if specified
  if (defined($for_usergroup_id) && $for_usergroup_id ne '') {
    $for_usergroup_id = int($for_usergroup_id);
    $where .= " AND for_usergroup=$for_usergroup_id";
  }

  # Filter by sender if specified (powers the "/msgs from me" link
  # on homenodes — see Page::message_inbox).
  if (defined($from_user_id) && $from_user_id ne '') {
    $from_user_id = int($from_user_id);
    $where .= " AND author_user=$from_user_id";
  }

  # Sort by message_id (auto-increment, monotonic with insert order) rather
  # than tstamp. `message.tstamp` has `ON UPDATE CURRENT_TIMESTAMP` in its
  # column definition, so archiving a row bumps it — sorting archived
  # messages by tstamp would put most-recently-archived first instead of
  # most-recently-received (#4005). message_id has no such side effect.
  # The display timestamp is still bumped on archive; tracked separately
  # in the schema migration that drops the ON UPDATE clause.
  my $csr = $this->{db}->sqlSelectMany("*","message", $where, "ORDER BY message_id DESC LIMIT $limit OFFSET $offset");
  my $records = [];
  while (my $row = $csr->fetchrow_hashref)
  {
    push @$records, $this->message_json_structure($row);
  }
  return $records;
}

sub get_unread_message_count
{
  my ($this, $user) = @_;

  $this->{db}->getRef($user);
  return 0 unless defined($user) and defined($user->{node_id});

  # Count unread (non-archived) messages for this user
  my $count = $this->{db}->sqlSelect(
    "COUNT(*)",
    "message",
    "for_user=$user->{node_id} AND archive=0"
  );

  return int($count || 0);
}

# SQL restricting message_outbox (Sent) rows to those sent to one user and/or usergroup.
# Sent rows don't store the recipient, and their text has come in several forms (#4701):
#   messages API / spam cannon:  you said "..." to [name], [other]   (groups: [name] (usergroup))
#   before 2026:                 you said "..." to <a href="/user/name">name</a> (sent  to 1 noder)
#                                ... <a href="/node/usergroup/name">name</a> (sent  to N noders and 1 group)
#   sendPrivateMessage:          just the message text (only the recipient's copy says who)
# Each form is matched: names in the recipient list after the last '" to ' (with LOCATE, so % and
# _ in names and messages are literal), or for plain text the recipient's own copy. Never by
# timestamp: archiving a Sent row updates its tstamp.
#
# The plain-text match compares MD5s against a DISTINCT derived table, which MySQL builds once.
# A correlated EXISTS comparing the mediumtext per Sent row timed out (25s+) on the busiest
# production Sent list (~21k rows); this form ran in about 0.1s there.
sub _sent_recipient_where
{
  my ($this, $author_id, $to_user_id, $for_usergroup_id) = @_;
  my $db  = $this->{db};
  my $dbh = $db->{dbh};
  $author_id = int($author_id);

  my $list = q{SUBSTRING_INDEX(message_outbox.msgtext, '" to ', -1)};
  my $said = q{message_outbox.msgtext LIKE 'you said "%'};
  my $has  = sub { return 'LOCATE(' . $dbh->quote($_[0]) . ", $list) > 0" };
  my $link = sub {    # legacy HTML link text, raw or HTML-escaped
    my ($title) = @_;
    my %seen;
    my @forms = grep { !$seen{$_}++ } ($title, $this->encodeHTML($title));
    return '(' . join(' OR ', map { $has->(">$_</a>") } @forms) . ')';
  };

  my $same_text = sub {    # plain-text Sent rows: the recipient's copy has the same text
    my ($who) = @_;
    return 'MD5(message_outbox.msgtext) IN (SELECT t.h FROM (SELECT DISTINCT MD5(m.msgtext) AS h'
      . " FROM message m WHERE m.author_user=$author_id AND $who) AS t)";
  };

  my @clauses;
  if (defined $to_user_id) {
    my $user = $db->getNodeById(int($to_user_id));
    return '0=1' unless $user;
    my ($t, $id) = ($user->{title}, int($to_user_id));
    push @clauses, '('
      . "($said AND " . $has->("[$t]") . ' AND NOT ' . $has->("[$t] (usergroup)") . ')'
      . " OR ($said AND " . $link->($t) . ' AND ' . $has->('/user/') . ')'
      . ' OR ' . $same_text->("m.for_user=$id")
      . ')';
  }
  if (defined $for_usergroup_id) {
    my $group = $db->getNodeById(int($for_usergroup_id));
    return '0=1' unless $group;
    my ($g, $id) = ($group->{title}, int($for_usergroup_id));
    push @clauses, '('
      . "($said AND " . $has->("[$g] (usergroup)") . ')'
      . " OR ($said AND " . $link->($g) . ' AND ' . $has->('/node/usergroup/') . ')'
      . ' OR ' . $same_text->("m.for_usergroup=$id")
      . ')';
  }
  return @clauses ? join(' AND ', @clauses) : '1=1';
}


sub get_sent_messages
{
  my ($this, $user, $limit, $offset, $archive, $to_user_id, $for_usergroup_id) = @_;

  $this->{db}->getRef($user);
  return unless defined($user) and defined($user->{node_id});

  $limit = int($limit);
  $limit ||= 15;
  $limit = 15 if ($limit < 0);
  $limit = 100 if ($limit > 100);

  $offset = int($offset // 0);
  $offset ||= 0;

  $archive = int($archive // 0);
  my $author_id = $user->{node_id};

  my $has_to_user = defined($to_user_id) && $to_user_id ne '' && int($to_user_id) > 0;
  my $has_ug     = defined($for_usergroup_id) && $for_usergroup_id ne '' && int($for_usergroup_id) > 0;
  my $dbh = $this->{db}->{dbh};

  # Sent is always backed by message_outbox: one row per send event, regardless of how many
  # recipients (group sends write 1 outbox row + N message rows; we want the 1, not the N).
  # Recipient/group filters: see _sent_recipient_where.
  my $where = "author_user=$author_id AND archive=$archive";
  if ($has_to_user || $has_ug) {
    $where .= ' AND ' . $this->_sent_recipient_where($author_id,
      ($has_to_user ? $to_user_id : undef), ($has_ug ? $for_usergroup_id : undef));
  }

  # Same reason as get_messages: message_outbox.tstamp has ON UPDATE
  # CURRENT_TIMESTAMP and would mis-sort archived sent rows by archive
  # time. message_id sorts by insert order regardless. (#4005)
  my $sql = "SELECT * FROM message_outbox WHERE $where "
          . "ORDER BY message_id DESC LIMIT $limit OFFSET $offset";
  my $sth = $dbh->prepare($sql);
  $sth->execute;
  my @rows;
  while (my $row = $sth->fetchrow_hashref) {
    $row->{for_user} = 0;
    $row->{for_usergroup} = 0;
    push @rows, $row;
  }

  # Enrich rows with recipient / group info from `message` so the UI can
  # show "Sent to X" / "Sent to group: Y". Best-effort: a row whose
  # `message` counterpart has been deleted by the recipient just renders
  # with a generic "Sent" label.
  if (@rows) {
    my @tstamps = map { $dbh->quote($_->{tstamp}) } @rows;
    my $tstamp_list = join ',', @tstamps;
    my $enrich = $this->{db}->sqlSelectMany(
      'tstamp, msgtext, for_user, for_usergroup',
      'message',
      "author_user=$author_id AND tstamp IN ($tstamp_list)"
    );
    my %lookup;
    while (my $m = $enrich->fetchrow_hashref) {
      # Key by (tstamp, msgtext). A group send writes one outbox row
      # but N message rows (one per recipient); they all share these
      # fields and the same for_usergroup, so picking any of them
      # yields the correct group display.
      my $key = $m->{tstamp} . '|' . ($m->{msgtext} // '');
      # Prefer rows with a group set (so group sends display "to group: X").
      if ( !$lookup{$key} || ( $m->{for_usergroup} && !$lookup{$key}{for_usergroup} ) ) {
        $lookup{$key} = $m;
      }
    }
    for my $row (@rows) {
      my $key = $row->{tstamp} . '|' . ($row->{msgtext} // '');
      next unless my $m = $lookup{$key};
      if ( $m->{for_usergroup} && $m->{for_usergroup} > 0 ) {
        $row->{for_usergroup} = $m->{for_usergroup};
      } else {
        $row->{for_user} = $m->{for_user} || 0;
      }
    }
  }

  return [ map { $this->message_json_structure($_) } @rows ];
}

sub get_message
{
  my ($this, $message_id) = @_;

  my $row = $this->{db}->sqlSelectHashref("*", "message", "message_id=".int($message_id));

  if($row->{message_id})
  {
    return $this->message_json_structure($row);
  }

  return;
}

sub message_json_structure
{
  my ($this, $message) = @_;

  my $for_usergroup = {};
  if($message->{for_usergroup})
  {
    $for_usergroup = $this->node_json_reference($message->{for_usergroup});
  }

  my $message_struct = {"message_id" => int($message->{message_id}), author_user => $this->node_json_reference($message->{author_user}), "msgtext" => $message->{msgtext}, for_user => $this->node_json_reference($message->{for_user}), "timestamp" => $this->iso_date_format($message->{tstamp}), "archive" => int($message->{archive})};

  if($message->{for_usergroup})
  {
    $message_struct->{for_usergroup} = $this->node_json_reference($message->{for_usergroup});
  }

  return $message_struct;
}

sub iso_date_format
{
  my ($this, $timestamp) = @_;
  
  return unless $timestamp;
  $timestamp =~ s/ /T/;
  $timestamp.="Z";
  return $timestamp;
}

sub node_json_reference
{
  my ($this, $node_id) = @_;

  my $node = $this->{db}->getNodeById($node_id);

  if($node)
  {
    return {"node_id" => int($node->{node_id}), "title" => $node->{title}, "type" => $node->{type}->{title}};
  }else{
    return {"node_id" => int(0), "title" => "(unknown)", "type" => "(unknown)"};
  }
}

sub can_see_message
{
  my ($this, $user, $message) = @_;

  if($message->{message_id} and $message->{for_user}->{node_id} == $user->{node_id})
  {
    return 1;
  }
  return 0;
}

sub delete_message
{
  my ($this, $message) = @_;

  if($message->{message_id})
  {
    $this->{db}->sqlDelete("message","message_id=$message->{message_id}");
    return $message->{message_id};
  }

  return;
}

sub message_archive_set
{
  my ($this, $message, $value) = @_;

  $this->{db}->sqlUpdate("message",{"archive"=>$value},"message_id=$message->{message_id}");
  return $message->{message_id};
}

sub get_message_count
{
  my ($this, $user, $box_type, $archive, $for_usergroup_id, $from_user_id, $to_user_id) = @_;

  $this->{db}->getRef($user);
  return 0 unless defined($user) and defined($user->{node_id});

  $archive = int($archive // 0);
  my $user_id = $user->{node_id};

  my $where;
  if ($box_type eq 'outbox') {
    my $has_to_user = defined($to_user_id) && $to_user_id ne '' && int($to_user_id) > 0;
    my $has_ug      = defined($for_usergroup_id) && $for_usergroup_id ne '' && int($for_usergroup_id) > 0;
    # Mirror get_sent_messages: Sent is always backed by message_outbox, so the row count is
    # the send-event count (no group-send fan-out), with the same recipient/group filter.
    $where = "author_user=$user_id AND archive=$archive";
    if ($has_to_user || $has_ug) {
      $where .= ' AND ' . $this->_sent_recipient_where($user_id,
        ($has_to_user ? $to_user_id : undef), ($has_ug ? $for_usergroup_id : undef));
    }
    return int($this->{db}->sqlSelect("count(*)", "message_outbox", $where) // 0);
  } else {
    # Default to inbox
    $where = "for_user=$user->{node_id} AND archive=$archive";

    # Filter by usergroup if specified
    if (defined($for_usergroup_id) && $for_usergroup_id ne '') {
      $for_usergroup_id = int($for_usergroup_id);
      $where .= " AND for_usergroup=$for_usergroup_id";
    }

    # Filter by sender if specified (matches the equivalent filter in
    # get_messages — keeps counts and listings in sync for "/msgs from me").
    if (defined($from_user_id) && $from_user_id ne '') {
      $from_user_id = int($from_user_id);
      $where .= " AND author_user=$from_user_id";
    }

    return int($this->{db}->sqlSelect("count(*)", "message", $where) // 0);
  }
}

sub sendPublicChatter
{
  my ($this, $user, $message, $vars) = @_;

  # Validate inputs
  return unless defined $user && defined $message && defined $vars;
  return unless $user->{user_id};

  # Check if user has public chatter disabled
  return if $vars->{publicchatteroff};

  # Truncate to 512 chars for public chatter
  $message = substr($message, 0, 512);

  # Check for duplicate message within time window
  my $messageInterval = 480;
  my $wherestr = "for_user=0 and tstamp >= date_sub(now(), interval $messageInterval second)";
  $wherestr .= ' and author_user='.$user->{user_id};

  my $lastmessage = $this->{db}->sqlSelect('trim(msgtext)', 'message', $wherestr." order by message_id desc limit 1");
  my $trimmedMessage = $message;
  $trimmedMessage =~ s/^\s+//;
  $trimmedMessage =~ s/\s+$//;
  if ($lastmessage eq $trimmedMessage)
  {
    return;
  }

  # Check if user is suspended from chat
  return if ($this->isSuspended($user,"chat"));

  # Check if user is infected (borged)
  return if (defined($vars->{infected}) and $vars->{infected} == 1);

  # Insert public chatter message
  $this->{db}->sqlInsert('message', {
    msgtext => $message,
    author_user => $user->{user_id},
    for_user => 0,
    room => $user->{in_room}
  });

  return 1;
}

sub processMessageCommand
{
  my ($this, $user, $message, $vars) = @_;

  # Validate inputs
  return unless defined $user && defined $message && defined $vars;
  return unless $user->{user_id};

  # Trim whitespace
  $message =~ s/^\s+|\s+$//g;
  return unless $message ne '';

  # A borged or chat-suspended member can't post to the room, but private-message commands
  # still work, as they do from the compose box (#4834). A borg that has run out ends here
  # rather than at the next page load.
  Everything::setVars($user, $vars) if $this->expire_borg_if_due($user, $vars);
  my $kept_out =
      $this->borg_active($vars) ? q|You are borged, so you can't chat until the countdown ends. You can still /msg.|
    : $this->isSuspended($user, 'chat') ? 'You are suspended from public chat. You can still /msg.'
    : undef;

  # Normalize command synonyms
  $message =~ s/^\/(small|aside|ooc|whispers?|monologue)\b/\/whisper/i;
  $message =~ s/^\/(aria|chant|song|rap|gregorianchant)\b/\/sing/i;
  $message =~ s/^\/(tomb|sepulchral|doom|reaper)\b/\/death/i;
  $message =~ s/^\/(conflagrate|immolate|singe|explode|limn)\b/\/fireball/i;
  $message =~ s/^\/my/\/me\'s/i;

  # /flip → /roll 1d2
  if ($message =~ /^\/(flip|coinflip)\s*$/i) {
    $message = "/rolls 1d2";
  }

  # Route commands
  my $result;

  if ($message =~ /^\/(?:msg|tell)(\?)?\s+(.+)/is) {
    # /msg? and /tell? are online-only messages
    $result = $this->handlePrivateMessageCommand($user, ($1 // '') . $2, $vars);
  }
  elsif ($message =~ /^\/invite\s+(\S+)/i) {
    $result = $this->handleInviteCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/chatteroff/i) {
    $result = $this->handleChatterOffCommand($user, $vars);
  }
  elsif ($message =~ /^\/chatteron/i) {
    $result = $this->handleChatterOnCommand($user, $vars);
  }
  elsif ($message =~ /^\/(unignore|ignore)\s+(.+)/i) {
    $result = $this->handleIgnoreCommand($user, $1, $2, $vars);
  }
  elsif ($message =~ /^\/help\s*(.*)$/i) {
    $result = $this->handleHelpCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/macro\s+(.+)$/i) {
    $result = $this->handleMacroCommand($user, $1, $vars);
  }
  elsif ($this->looks_like_mistyped_msg($message, $vars)) {
    # A botched /msg ("/mgs bob ...", "msg bob ...") would post a private message to the
    # room. Hold it back, as the old chatterbox did, unless the member turned that off.
    return { success => 0, error => q|That looks like a mistyped /msg, so it wasn't posted. Use /msg <user> <text>.| };
  }
  elsif ($kept_out) {
    # Everything below posts to the room or acts on it
    return { success => 0, error => $kept_out };
  }
  elsif ($message =~ /^\/me\s+(.+)/i || $message =~ /^\/me\'s\s+(.+)/i) {
    $result = $this->handleMeCommand($user, $message, $vars);
  }
  elsif ($message =~ /^\/rolls?\s+(.*)$/i) {
    $result = $this->handleRollCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/fireball\s+(.+)/i) {
    $result = $this->handleFireballCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/sanctify\s+(.+)/i) {
    $result = $this->handleSanctifyCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/borg\s+(\S+)/i) {
    $result = $this->handleBorgCommand($user, $message, $vars);
  }
  elsif ($message =~ /^\/fakeborg\s+(.+)/i) {
    $result = $this->handleFakeborgCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/drag\s+(\S+)/i) {
    $result = $this->handleDragCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/topic\s+(.+)$/i) {
    $result = $this->handleTopicCommand($user, $1, $vars);
  }
  elsif ($message =~ /^\/sayas\s+(\S+)\s+(.+)$/si) {
    $result = $this->handleSayasCommand($user, $1, $2, $vars);
  }
  elsif ($message =~ /^\/(whisper|sing|death|sings|me\'s)\s+/i) {
    # Commands that display in React Chatterbox with special formatting
    $result = $this->sendPublicChatter($user, $message, $vars);
  }
  elsif ($message =~ /^\//) {
    # Unknown command - check easter eggs
    $result = $this->handleEasterEggCommand($user, $message, $vars);
  }
  else {
    # Plain chatter
    $result = $this->sendPublicChatter($user, $message, $vars);
  }

  # Handle responses from command handlers
  if (ref($result) eq 'HASH' && exists $result->{success}) {
    # Pass through structured responses (success, error, warning, etc.)
    return $result;
  }

  # Convert truthy/falsy to success response for legacy handlers. Anything that posts to the
  # room is refused while public chatter is off (#4868); say so rather than "not posted".
  return { success => 1 } if $result;
  return { success => 0, error => q|Public chatter is off, so your message wasn't posted. Type /chatteron to turn it back on.| }
    if $vars->{publicchatteroff};
  return { success => 0, error => 'Message not posted' };
}

sub handleMeCommand
{
  my ($this, $user, $message, $vars) = @_;

  # /me action → plain action text
  # /me's action → same
  # Just send the command as-is, React Chatterbox will format it
  return $this->sendPublicChatter($user, $message, $vars);
}

sub handleRollCommand
{
  my ($this, $user, $roll_spec, $vars) = @_;

  my $result = $this->processDiceRoll($roll_spec);

  if ($result->{success}) {
    return $this->sendPublicChatter($user, $result->{message}, $vars);
  }

  # Error message
  my $error_msg = $result->{message} || "/rolls poorly, format: 3d6[+1]";
  return $this->sendPublicChatter($user, $error_msg, $vars);
}

sub handlePrivateMessageCommand
{
  my ($this, $user, $rest, $vars) = @_;

  # Parse: /msg user message or /msg {user1 user2} message
  # ONO (online-only) indicated by ? suffix: /msg? user message

  my $is_ono = 0;
  my @recipients;
  my $message_text;

  # Check for ONO marker in command or recipients
  if ($rest =~ /^\?\s*(.+)$/) {
    $is_ono = 1;
    $rest = $1;
  }

  # Parse recipients and message
  if ($rest =~ /^\{(.+?)\}\??\s+(.+)$/s) {
    # Multiple recipients: /msg {user1 user2} message
    @recipients = split(/\s+/, $1);
    $message_text = $2;
    $is_ono = 1 if $rest =~ /\}\?/;
  }
  elsif ($rest =~ /^(\S+)\??\s+(.+)$/s) {
    # Single recipient: /msg user message
    @recipients = ($1);
    $message_text = $2;
    $is_ono = 1 if $1 =~ /\?$/;
    $recipients[0] =~ s/\?$//;
  }
  else {
    # Invalid format
    return;
  }

  return unless $message_text && $message_text =~ /\S/;

  # Send via sendPrivateMessage
  my $result = $this->sendPrivateMessage(
    $user,
    \@recipients,
    $message_text,
    { online_only => $is_ono }
  );

  # Check if any users blocked the message
  if ($result->{errors} && @{$result->{errors}}) {
    # Check if message was sent to anyone (partial success for usergroup)
    if ($result->{sent_to} && @{$result->{sent_to}}) {
      # Partial success - some members blocked, but message delivered to others
      my $blocked_count = scalar @{$result->{errors}};
      my $warning_msg = $blocked_count == 1
        ? "Message sent, but 1 user is blocking you"
        : "Message sent, but $blocked_count users are blocking you";
      # User is in the usergroup so they'll receive their own message - trigger poll
      return { success => 1, warning => $warning_msg, poll_messages => 1 };
    } else {
      # Complete failure - all recipients blocked (direct message)
      my $error_msg = join(', ', @{$result->{errors}});
      return { success => 0, error => $error_msg };
    }
  }

  # If sent to usergroup (result includes sent_to array), trigger message poll
  # since the sender is a member and will receive their own message
  my $poll_messages = ($result->{sent_to} && @{$result->{sent_to}}) ? 1 : 0;

  return $result->{success} ? { success => 1, poll_messages => $poll_messages } : { success => 0, error => 'Message not sent' };
}

sub handleHelpCommand
{
  my ($this, $user, $topic, $vars) = @_;

  # Load help topics setting node
  my $help_topics_node = $this->{db}->getNode('help topics', 'setting');
  unless ($help_topics_node) {
    return { success => 0, error => 'Help system unavailable' };
  }

  my $help_vars = $this->getVars($help_topics_node);
  unless ($help_vars) {
    return { success => 0, error => 'Help system unavailable' };
  }

  # Clean up topic (trim whitespace, convert spaces to underscores, lowercase)
  $topic =~ s/^\s+|\s+$//g;
  $topic =~ s/\s+/_/g;
  $topic = lc($topic);

  # If no topic specified, show general help
  $topic = 'help' unless $topic;

  # Look up topic
  my $help_text = $help_vars->{$topic};
  unless ($help_text) {
    return { success => 0, error => "Unknown help topic: $topic. Try /help for a list of topics." };
  }

  # Handle alias redirects (topics that start with "/help other_topic")
  if ($help_text =~ /^\/help\s+(.+)$/i) {
    # This is an alias, recursively look up the real topic
    my $redirect_topic = $1;
    return $this->handleHelpCommand($user, $redirect_topic, $vars);
  }

  # Decode HTML entities in help text
  # Help topics are stored with HTML entities like &lt; &gt; &amp;
  # We need to decode them so they display correctly in React
  use HTML::Entities;
  $help_text = decode_entities($help_text);

  # Send help message from Virgil
  my $virgil = $this->{db}->getNode('Virgil', 'user');
  unless ($virgil) {
    return { success => 0, error => 'Help system unavailable (Virgil not found)' };
  }

  # Send as private message from Virgil to the user
  my $result = $this->sendPrivateMessage($virgil, $user, $help_text);

  if ($result->{success}) {
    # Return success with flag to trigger immediate message poll
    return { success => 1, poll_messages => 1 };
  } else {
    return { success => 0, error => "Could not send help message: $result->{error}" };
  }
}

sub handleFireballCommand
{
  my ($this, $user, $target_name, $vars) = @_;

  # Level 15 (admins skip the level, not the egg)
  my $minLvl = 15;
  unless ($this->getLevel($user) >= $minLvl || $this->isAdmin($user)) {
    return { success => 0, error => "You must be level $minLvl or higher to use /fireball" };
  }

  # Find recipient
  my $recipient = $this->{db}->getNode($target_name, 'user');
  unless ($recipient) {
    $target_name =~ s/_/ /g;
    $recipient = $this->{db}->getNode($target_name, 'user');
  }

  unless ($recipient && !$this->isGuest($recipient)) {
    return { success => 0, error => "User '$target_name' not found" };
  }

  # Can't fireball yourself
  if ($recipient->{user_id} == $user->{user_id}) {
    return { success => 0, error => "You cannot fireball yourself" };
  }

  # No egg: the fireball fizzles, in public
  unless ($vars->{easter_eggs} && $vars->{easter_eggs} > 0) {
    return $this->sendPublicChatter($user, "/me's fireball fizzles.", $vars);
  }

  # Post first and spend the egg only if it went up, as the other egg commands do
  my @verbs = qw(fireball conflagrate immolate singe explode limn);
  my $verb = $verbs[ int(rand(10)) ] // 'fireball';
  my $posted = $this->sendPublicChatter($user, "/$verb $recipient->{title}", $vars);
  return $posted unless $posted;

  $vars->{easter_eggs}--;
  Everything::setVars($user, $vars);

  # 5 GP and a point of sanctity, from a fresh copy so nothing stale is written back
  $recipient = $this->{db}->getNodeById($recipient->{node_id}, 'force');
  $recipient->{sanctity} = ($recipient->{sanctity} || 0) + 1;
  $this->{db}->update_node_except_balances($recipient, -1);
  $this->adjustGP($recipient, 5);

  my $from = $this->{db}->getNode('fireball', 'user') || $this->{db}->getNode('Cool Man Eddie', 'user');
  $this->sendPrivateMessage($from, $recipient->{node_id},
    "WHOOSH! You feel yourself engulfed in flames! It burns! It burns! Or does it? After a moment, "
    . "you feel a pleasant sensation. Like a warm embrace. And you realize that this is not fire "
    . "after all, but [5 GP|love]. The kind of love that could only have come from user [$user->{title}].")
    if $from;

  return { success => 1 };
}

sub handleSanctifyCommand
{
  my ($this, $user, $target_name, $vars) = @_;

  my $recipient = $this->{db}->getNode($target_name, 'user');
  unless ($recipient) {
    $target_name =~ s/_/ /g;
    $recipient = $this->{db}->getNode($target_name, 'user');
  }
  return { success => 0, error => "User '$target_name' not found" } unless $recipient;

  my $result = $this->sanctify_user($user, $recipient, { in_catbox => 1 });
  return $result unless $result->{success};

  # The GP has moved, so it worked even if the room declines the post (a repeat, chatter off)
  $this->sendPublicChatter($user, "/sanctify $recipient->{title}", $vars);
  return { success => 1 };
}

# Sanctify a member: the giver (level 11+, or an editor) gives 10 GP of their own and the
# recipient gains a point of sanctity, is told by Cool Man Eddie, and it's logged. Neither
# may have opted out of GP; only admins may sanctify themselves. Shared by the Sanctify
# page (API::sanctify) and the chatterbox /sanctify. $opts: anonymous (leave the giver's
# name out of the message), in_catbox (say it happened in the chatterbox).
# Returns { success => 1, amount, recipient } or { success => 0, error }.
our $SANCTIFY_MIN_LEVEL = 11;
our $SANCTIFY_AMOUNT    = 10;

sub sanctify_user
{
  my ($this, $giver, $recipient, $opts) = @_;
  $opts ||= {};
  my $db = $this->{db};
  my ($min_level, $amount) = ($SANCTIFY_MIN_LEVEL, $SANCTIFY_AMOUNT);

  $giver = $db->getNodeById($giver->{node_id}, 'force');
  return { success => 0, error => 'You must be logged in.' } if !$giver || $this->isGuest($giver);
  my $vars = $this->getVars($giver) || {};

  return { success => 0, error => 'You have opted out of the GP system.' } if $vars->{GPoptout};
  return { success => 0, error => "You must be at least Level $min_level to sanctify users." }
    if $this->getLevel($giver) < $min_level && !$this->isEditor($giver);
  return { success => 0, error => "You need at least $amount GP to sanctify a user." }
    if ($giver->{GP} || 0) < $amount;

  $recipient = $db->getNodeById(ref $recipient ? $recipient->{node_id} : $recipient, 'force');
  return { success => 0, error => 'User not found.' }
    unless $recipient && $recipient->{type}{title} eq 'user' && !$this->isGuest($recipient);
  return { success => 0, error => 'You cannot sanctify yourself.' }
    if $recipient->{node_id} == $giver->{node_id} && !$this->isAdmin($giver);
  return { success => 0, error => "$recipient->{title} has opted out of the GP system." }
    if ($this->getVars($recipient) || {})->{GPoptout};

  # A fresh copy, so nothing stale is written back with the sanctity
  $recipient->{sanctity} = ($recipient->{sanctity} || 0) + 1;
  $db->update_node_except_balances($recipient, -1);

  $this->adjustGP($recipient, $amount);
  $this->adjustGP($giver, -$amount);

  $this->securityLog(SECLOG_SANCTIFY, $giver, "$giver->{title} sanctified $recipient->{title} with $amount GP"
    . ($opts->{in_catbox} ? ' in the chatterbox.' : '.'), $recipient);

  if (my $eddie = $db->getNode('Cool Man Eddie', 'user')) {
    my $where = $opts->{in_catbox} ? ' in the catbox' : '';
    my $by = $opts->{anonymous} ? '' : " by [$giver->{title}]";
    $this->sendPrivateMessage($eddie, $recipient->{node_id}, "Whoa! You've been [Sanctify|sanctified]$where$by!");
  }

  return { success => 1, amount => $amount, recipient => $recipient };
}

sub handleInviteCommand
{
  my ($this, $user, $target_name, $vars) = @_;

  my $room_text;
  if ($user->{in_room}) {
    my $room = $this->{db}->getNodeById($user->{in_room});
    $room_text = $room ? $room->{title} : 'my room';
  } else {
    $room_text = 'outside';
  }

  # Convert to private message
  my $message = "come join me in [$room_text]";
  if ($user->{in_room}) {
    $message = "come join me in [$room_text]";
  } else {
    $message = "come join me outside";
  }

  return $this->sendPrivateMessage($user, $target_name, $message, {});
}

sub handleChatterOffCommand
{
  my ($this, $user, $vars) = @_;

  # Set publicchatteroff preference
  $vars->{publicchatteroff} = 1;
  Everything::setVars($user, $vars);

  # The chatterbox switches to its "chatter off" notice without a reload
  return { success => 1, public_chatter_off => 1 };
}

sub handleChatterOnCommand
{
  my ($this, $user, $vars) = @_;

  # Remove publicchatteroff preference
  delete $vars->{publicchatteroff};
  Everything::setVars($user, $vars);

  return { success => 1, public_chatter_off => 0 };
}

sub handleBorgCommand
{
  my ($this, $user, $message, $vars) = @_;

  # Only chanops and admins can borg
  my $is_chanop = $this->isChanop($user, "nogods");
  my $is_admin = $this->isAdmin($user);

  unless ($is_chanop || $is_admin) {
    return { success => 0, error => "You must be a chanop or administrator to use /borg" };
  }

  # Parse: /borg username [reason]
  my ($target_name, $reason);
  if ($message =~ /^\/borg\s+(\S+)\s+(.+?)$/i) {
    $target_name = $1;
    $reason = $2;
  } elsif ($message =~ /^\/borg\s+(\S+)/i) {
    $target_name = $1;
  } else {
    return { success => 0, error => "Usage: /borg username [reason]" };
  }

  # Get target user (handle underscores)
  my $target = $this->{db}->getNode($target_name, 'user');
  $target_name =~ s/_/ /g;
  $target = $this->{db}->getNode($target_name, 'user') unless $target;

  # Get EDB (borgbot)
  my $borg = $this->{db}->getNode('EDB', 'user');

  unless ($target) {
    # Send error message via EDB (borgbot) for legacy compatibility
    $this->{db}->sqlInsert('message', {
      msgtext => "Can't borg 'em, $target_name doesn't exist on this system!",
      author_user => $borg->{node_id},
      for_user => $user->{user_id}
    });
    return { success => 0, error => "User '$target_name' not found" };
  }

  $target_name = $target->{title}; # Ensure proper case

  # Send message to target
  my $send_message = '[' . $user->{title} . '] instructed me to eat you';
  if ($reason) {
    $send_message .= ': ' . $reason;
  }

  $this->{db}->sqlInsert('message', {
    msgtext => $send_message,
    author_user => $borg->{node_id},
    for_user => $target->{node_id}
  });

  # Send confirmation to borger
  my $confirm_message = 'you instructed me to eat [' . $target_name . '] (' . $target->{node_id} . ')';
  if ($reason) {
    $confirm_message .= ': ' . $reason;
  }

  $this->{db}->sqlInsert('message', {
    msgtext => $confirm_message,
    author_user => $borg->{node_id},
    for_user => $user->{user_id}
  });

  # Record the borg START TIME. Downstream consumers (the Chatterbox countdown
  # and the borg-expiry check) treat `borged` as a unix timestamp:
  # the borg lasts 300 + 60*(2*numborged) seconds from this moment. (Storing a
  # bare flag here was a regression from the message-opcode port -- it made the
  # countdown compute against epoch 1970 and showed "spit you out" immediately.)
  my $target_vars = $this->getVars($target);
  # Each borg escalates the next one's length: cooldown = 300 + 60*(2*numborged)s.
  $target_vars->{numborged} = ($target_vars->{numborged} || 0) + 1;
  $target_vars->{borged} = time();
  Everything::setVars($target, $target_vars);

  # Nothing is said in the room (off since 2008, #4949): only the two of them are told.
  return 1;
}

# Is a borg still running? `$vars->{borged}` is the unix timestamp of the borging; a
# borg lasts 300 + 60*(2*numborged) seconds, counting numborged as 1 if it's unset
# or not a number (VARS stores 0 as " "). A legacy `borged=1` flag reads as long
# over. Pure: changes nothing. The chatterbox countdown uses the same formula.
sub borg_active
{
  my ($this, $vars) = @_;
  return 0 unless $vars && $vars->{borged};
  my ($count) = ($vars->{numborged} // '') =~ /^\s*(-?\d+)\s*$/;
  $count ||= 1;
  return (time - $vars->{borged} < 300 + 60 * 2 * $count) ? 1 : 0;
}

# Expire a due borg. `$vars->{borged}` is the unix timestamp of the borging; a
# borg lasts 300 + 60*(2*numborged) seconds. If that window has passed (or the
# value is a legacy `1` flag, which always reads as long-expired), clear it,
# remember it in lastborg, drop the room borgd flag, and return 1 ("just
# expired this call"). Returns 0 if still borged or not borged. Guests are never
# borged. Mutates $vars in place (the caller persists it). Mirrors the old
# personal_session XML ticker, which the React client no longer polls.
sub expire_borg_if_due
{
  my ($this, $user, $vars) = @_;
  return 0 if $this->isGuest($user);
  return 0 unless $vars->{borged};
  return 0 if $this->borg_active($vars);

  $this->unborg_user($user, $vars);
  return 1;
}

# Clear an active borg for $user: remember it in `lastborg`, drop the `borged` var, and
# clear the room `borgd` flag. Mutates $vars in place (the caller persists it). Shared by
# the auto-expiry above and the manual admin force-unborg (Everything::API::
# nate_s_secret_unborg_doc, #4468) -- one implementation, two callers.
sub unborg_user
{
  my ($this, $user, $vars) = @_;
  $vars->{lastborg} = $vars->{borged} if $vars->{borged};
  delete $vars->{borged};
  $this->{db}->sqlUpdate('room', { borgd => '0' }, 'member_user=' . $user->{node_id});
  return 1;
}

# /drag <user> -- chanop/admin: move a user into your room and pin them there
# for 5 minutes. Ported from the retired `message` opcode (#4198 burndown).
sub handleDragCommand
{
  my ($this, $user, $target_name, $vars) = @_;

  unless ($this->isChanop($user, "nogods") || $this->isAdmin($user)) {
    return { success => 0, error => "You must be a chanop or administrator to use /drag" };
  }

  my $target = $this->{db}->getNode($target_name, 'user');
  unless ($target) {
    (my $spaced = $target_name) =~ s/_/ /g;
    $target = $this->{db}->getNode($spaced, 'user');
  }

  my $edb = $this->{db}->getNode('EDB', 'user');
  unless ($target) {
    $this->{db}->sqlInsert('message', {
      msgtext => "Could not find user to drag: '$target_name'",
      author_user => $edb->{node_id},
      for_user => $user->{node_id}
    });
    return { success => 0, error => "User '$target_name' not found" };
  }

  my $room = $user->{in_room} || 0;
  my $room_title = "outside";
  if ($room != 0) {
    my $room_node = $this->{db}->getNodeById($room);
    $room_title = $room_node ? "into $room_node->{title}" : "into the room";
  }

  $this->changeRoom($target, $room, "force");
  $this->suspendUser($target, "changeroom", $user, 60 * 5);  # 5 minutes

  $this->{db}->sqlInsert('message', {
    msgtext => "You have been dragged $room_title for five minutes",
    for_user => $target->{node_id},
    author_user => $edb->{node_id}
  });

  return 1;
}

# /fakeborg <name> -- chanop/admin: EDB announces a (fake) borging in the room,
# without actually borging anyone. Ported from the retired `message` opcode.
sub handleFakeborgCommand
{
  my ($this, $user, $target, $vars) = @_;

  unless ($this->isChanop($user, "nogods") || $this->isAdmin($user)) {
    return { success => 0, error => "You must be a chanop or administrator to use /fakeborg" };
  }
  $target =~ s/^\s+|\s+$//g;
  return { success => 0, error => "Usage: /fakeborg <name>" } unless length $target;

  my $edb = $this->{db}->getNode('EDB', 'user');
  my @bursts = (
    '*BURP*', 'Mmmm...', "[$target] is good food!", "[$target] was tasty!",
    "keep 'em coming!", "[$target] yummy! More!", '[EDB] needed that!',
    '*GULP*', 'moist noder flesh', '*B R A P *'
  );
  my $msg = "/me has swallowed [$target]. " . $bursts[int(rand(@bursts))];

  $this->{db}->sqlInsert('message', {
    msgtext => $msg,
    author_user => $edb->{node_id},
    for_user => 0,
    room => $user->{in_room}
  });

  return 1;
}

# /topic <text> -- chanop/admin: set the current room's topic for free (the
# token-gated path is API/giftshop set_topic; both write the same 'Room topics'
# setting). Ported from the retired `message` opcode.
sub handleTopicCommand
{
  my ($this, $user, $topic, $vars) = @_;

  unless ($this->isChanop($user, "nogods") || $this->isAdmin($user)) {
    return { success => 0, error => "You must be a chanop or administrator to use /topic" };
  }

  $topic =~ s/^\s+|\s+$//g;
  return { success => 0, error => "Usage: /topic <text>" } unless length $topic;

  $topic = $this->htmlScreen($topic);
  return { success => 0, error => "Invalid topic." }
    if $topic eq '' || $topic =~ /^No information/i;

  my $room = $user->{in_room} || 0;
  my $settingsnode = $this->{db}->getNode('Room topics', 'setting');
  my $topics = $this->getVars($settingsnode);
  $topics->{$room} = $topic;
  Everything::setVars($settingsnode, $topics);

  my $room_node = $room ? $this->{db}->getNodeById($room) : undef;
  my $room_name = $room == 0 ? "outside"
    : ($room_node ? $room_node->{title} : "missing room ($room)");
  $this->securityLog(SECLOG_GIFTSHOP_TOPIC, $user,
    "[$user->{title}\[user\]] changed $room_name topic to '$topic'");

  return { success => 1, message => "Topic set." };
}

# /sayas <user> <text> -- admin only: speak as one of the system personas.
# Intentionally kept admin-only (the legacy opcode allowed chanops; we do not
# broaden impersonation). Ported from the retired `message` opcode.
sub handleSayasCommand
{
  my ($this, $user, $as_name, $text, $vars) = @_;

  unless ($this->isAdmin($user)) {
    return { success => 0, error => "You must be an administrator to use /sayas" };
  }

  my %personas = (
    webster  => 'Webster 1913', edb    => 'EDB',     klaproth => 'Klaproth',
    eddie    => 'Cool Man Eddie', bear  => 'Giant Teddy Bear',
    virgil   => 'Virgil', guest => 'Guest User', gu => 'Guest User',
  );
  my $persona_title = $personas{ lc $as_name };
  unless ($persona_title) {
    return { success => 0,
      error => "To sayas, give a user: EDB, eddie, virgil, Bear, Klaproth, Webster, or guest" };
  }
  my $persona = $this->{db}->getNode($persona_title, 'user');
  return { success => 0, error => "Persona '$persona_title' not found" } unless $persona;

  $this->{db}->sqlInsert('message', {
    msgtext => $text,
    author_user => $persona->{node_id},
    for_user => 0,
    room => $user->{in_room}
  });

  return 1;
}

# /ignore <user> and /unignore <user> -- any logged-in user. Routes through the
# modern user->set_message_ignore (same mechanism as API/messageignores).
# Ported from the retired `message` opcode (which called htmlcode ignoreUser).
sub handleIgnoreCommand
{
  my ($this, $user, $which, $target_name, $vars) = @_;

  $target_name =~ s/^\s+|\s+$//g;
  return { success => 0, error => "Usage: /$which <user>" } unless length $target_name;

  my $target = $this->{db}->getNode($target_name, 'user');
  unless ($target) {
    (my $spaced = $target_name) =~ s/_/ /g;
    $target = $this->{db}->getNode($spaced, 'user');
  }
  return { success => 0, error => "User '$target_name' not found" } unless $target;

  my $me = $this->node_by_id($user->{node_id});
  return { success => 0, error => "Could not load your account" }
    unless $me && $me->can('set_message_ignore');

  if (lc($which) eq 'unignore') {
    $me->set_message_ignore($target->{node_id}, 0);
    return { success => 1, message => "No longer ignoring $target->{title}." };
  }
  else {
    $me->set_message_ignore($target->{node_id}, 1);
    return { success => 1, message => "Now ignoring $target->{title}." };
  }
}

# Chat command words the chatterbox shows in the room as typed (the old opcode's list):
# with no text after them they don't reach their handlers, and still post as before.
my %ROOM_COMMAND_WORDS = map { $_ => 1 }
  qw(small aside whisper whispers death monologue sing sings me me's roll rolls fireball sanctify);

# A "/word" that isn't a chat command. The old chatterbox told the sender "You typed an
# invalid command" and posted nothing, so a typo never reached the room; members who set
# noTypoCheck get it posted as typed.
sub unknownChatCommand
{
  my ($this, $user, $message, $vars) = @_;
  my ($word) = $message =~ m{^/(\S*)};
  $word //= '';
  return $this->sendPublicChatter($user, $message, $vars)
    if $vars->{noTypoCheck} || $ROOM_COMMAND_WORDS{lc $word};
  return { success => 0, error => qq|"/$word" isn't a chat command, so nothing was posted. Type /help for the list.| };
}

# Does this look like a botched /msg ("/mgs bob hi", "msg bob hi", "/smg bob hi")? The
# old chatterbox's check: an optional leading symbol, then a three-letter word that is
# one slip from "msg", then more text. Off when the member set noTypoCheck.
sub looks_like_mistyped_msg
{
  my ($this, $message, $vars) = @_;
  return 0 if $vars && $vars->{noTypoCheck};
  return $message =~ /^[^\w\s]?(?:[a-z]sg|ms[a-z]|smg|mgs)\??\s+\S/i ? 1 : 0;
}

sub handleEasterEggCommand
{
  my ($this, $user, $message, $vars) = @_;

  # If the 'egg commands' setting is missing or empty we can't recognize
  # any eggs — treat the message as plain chatter so users aren't blocked
  # from saying things that happen to start with a slash.
  my $egg_commands = $this->{db}->getNode('egg commands', 'setting');
  my $egg_vars = $egg_commands ? $this->getVars($egg_commands) : undef;

  # Recognise a slash-command shape. With no target we can't possibly be
  # an egg, so fall through to plain chatter immediately.
  return $this->unknownChatCommand($user, $message, $vars)
    unless $message =~ /^\/(\S+)\s+(.+?)\s*$/;

  my $phrase      = $1;
  my $target_name = $2;

  # Look up the command. Try without trailing 's' if not found (plurals).
  my $phrase_key  = $phrase;
  $phrase_key = substr( $phrase, 0, -1 )
    if $egg_vars && !$egg_vars->{$phrase};

  # Not a known egg at all: say so rather than posting it (or the generic
  # "Message not posted").
  unless ( $egg_vars && $egg_vars->{$phrase_key} ) {
    return $this->unknownChatCommand( $user, $message, $vars );
  }

  # From here down it IS a known egg — return specific errors so users
  # know why the command didn't fire (#4058).
  unless ( $vars->{easter_eggs} && $vars->{easter_eggs} > 0 ) {
    return { success => 0,
      error => "You're out of easter eggs. Visit the Gift Shop for more." };
  }

  # Find recipient (allow underscores → spaces for chat ergonomics)
  my $recipient = $this->{db}->getNode( $target_name, 'user' );
  unless ($recipient) {
    ( my $with_spaces = $target_name ) =~ tr/_/ /;
    $recipient = $this->{db}->getNode( $with_spaces, 'user' );
    $target_name = $with_spaces if $recipient;
  }

  unless ($recipient) {
    return { success => 0, error => qq|User "$target_name" not found.| };
  }

  if ( $recipient->{user_id} == $user->{user_id} ) {
    return { success => 0, error => "You can't use an easter egg on yourself." };
  }

  # Substitute the action text from the egg commands setting and emit
  # as a /me-style action, so the React chatterbox renders it via the
  # existing /me handler instead of dropping the raw "/cmd target" into
  # chat verbatim. Convention in the setting blob: if the action text
  # contains '~', substitute target there; otherwise append.
  my $action_text = $egg_vars->{$phrase_key};
  my $msg;
  if ( $action_text =~ /~/ ) {
    ( $msg = $action_text ) =~ s/~/$target_name/g;
  } else {
    $msg = "$action_text $target_name";
  }

  # The egg is spent only when the action actually reaches chat
  # (sendPublicChatter declines repeats and some account states).
  my $posted = $this->sendPublicChatter( $user, "/me $msg", $vars );
  return $posted unless $posted;

  $vars->{easter_eggs}--;
  Everything::setVars( $user, $vars );
  $this->adjustGP( $recipient, 3 );
  return $posted;
}

sub handleMacroCommand
{
  my ($this, $user, $args, $vars) = @_;

  # Macros are editor-only
  unless ($this->isEditor($user)) {
    return { success => 0, error => "Sorry, you aren't allowed to use macros yet." };
  }

  # Parse: macroname [param1 param2 ...]
  my ($macro_name, $params) = $args =~ /^(\S+)\s*(.*)?$/;
  return { success => 0, error => "Invalid macro syntax. Use: /macro name [params]" } unless $macro_name;

  # Validate macro name
  unless ($macro_name =~ /^[A-Za-z0-9_\-]+$/) {
    return { success => 0, error => "\"$macro_name\" isn't a valid macro name" };
  }

  # Check if macro exists in user vars
  my $macro_text = $vars->{'chatmacro_' . $macro_name};
  unless ($macro_text) {
    return { success => 0, error => "\"$macro_name\" doesn't exist. Define Macros in Admin Settings." };
  }

  # Execute the macro
  return $this->executeMacro($user, $macro_name, $macro_text, $params // '', $vars);
}

sub executeMacro
{
  my ($this, $user, $macro_name, $macro_text, $params, $vars) = @_;

  my $username = $user->{title};
  $username =~ s/ /_/g;

  # Build args array: $0 = username, $1+ = params
  my @args = ($username);
  push @args, split(/\s+/, $params) if $params;

  my $messages_sent = 0;
  my @errors = ();

  # Process each line of the macro
  my @lines = split(/\n/, $macro_text);
  for my $line (@lines) {
    # Skip empty lines and comments
    next if $line =~ /^\s*$/;
    next if $line =~ /^\s*#/;

    # Only /say commands are supported
    next unless $line =~ /^\s*\/say\s+(.+)$/i;
    my $command = $1;

    # Expand variables
    my @parts = split(/\s+/, $command);
    my @expanded = ();

    for my $part (@parts) {
      if ($part =~ /^\$(\d+)\+$/) {
        # $N+ means arg N and everything after
        my $n = $1;
        push @expanded, @args[$n .. $#args] if $n <= $#args;
      }
      elsif ($part =~ /^\$(\d+)$/) {
        # $N means arg N
        my $n = $1;
        push @expanded, $args[$n] if defined $args[$n];
      }
      elsif ($part =~ /^\$\*$/) {
        # $* means all params (excluding $0)
        push @expanded, @args[1 .. $#args] if @args > 1;
      }
      else {
        # Convert curly braces to square brackets (legacy compatibility)
        $part =~ s/\{/[/g;
        $part =~ s/\}/]/g;
        push @expanded, $part;
      }
    }

    my $expanded_message = join(' ', @expanded);
    next unless $expanded_message;

    # Process the expanded message as a command
    my $result = $this->processMessageCommand($user, $expanded_message, $vars);
    if (ref($result) eq 'HASH' && $result->{success}) {
      $messages_sent++;
    }
    elsif (ref($result) eq 'HASH' && $result->{error}) {
      push @errors, $result->{error};
    }
  }

  if ($messages_sent > 0) {
    return { success => 1, info => "Macro '$macro_name' executed ($messages_sent message(s) sent)" };
  }
  elsif (@errors) {
    return { success => 0, error => "Macro '$macro_name' failed: " . join('; ', @errors) };
  }
  else {
    return { success => 0, error => "Macro '$macro_name' produced no output" };
  }
}

sub getRecentChatter
{
  my ($this, $params) = @_;

  # Extract parameters with defaults
  my $limit = int($params->{limit} || 30);
  my $offset = int($params->{offset} || 0);
  my $room = int($params->{room} || 0);
  my $since = $params->{since}; # Optional timestamp for incremental updates
  # Accept only a timestamp ("2025-11-24T12:00:00Z" or "2025-11-24 12:00:00"); anything else
  # falls back to the default time window.
  $since = undef unless defined($since)
    && $since =~ /^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?Z?$/;
  my $user = $params->{user}; # Optional user for filtering blocked authors

  # Enforce limits
  $limit = 30 if ($limit < 1);
  $limit = 100 if ($limit > 100);
  $offset = 0 if ($offset < 0);

  # Build where clause
  my $where = "for_user=0";
  # Always filter by room (including room=0 for "outside")
  $where .= " and room=$room";

  # ALWAYS filter by time window (consistency between initial load and API refresh)
  # If 'since' parameter provided, use that; otherwise use configured time window
  if ($since) {
    # since should be ISO timestamp like "2025-11-24T12:00:00Z"
    $since =~ s/T/ /;
    $since =~ s/Z$//;
    $where .= " and tstamp > '$since'";
  } else {
    # Default: use configured chatter time window (default 5 minutes)
    my $window_minutes = $this->{conf}->chatter_time_window_minutes;
    my $time_ago = $this->{db}->sqlSelect("DATE_SUB(NOW(), INTERVAL $window_minutes MINUTE)");
    $where .= " and tstamp > '$time_ago'";
  }

  # Fetch recent chatter. Tie-break on message_id: message.tstamp is a 1-second-granularity
  # TIMESTAMP, so ordering on it alone leaves messages sent in the same second in an arbitrary
  # order -- two people chattering at once could render out of order, and a paged fetch could
  # repeat or skip a row across pages. message_id is the auto-increment PK, so it restores a
  # total order. (Same tie-break usergroup_message_archive already applies.) #4554
  my $csr = $this->{db}->sqlSelectMany("*", "message", $where, "ORDER BY tstamp DESC, message_id DESC LIMIT $limit OFFSET $offset");
  my $records = [];

  # Get list of users this user has blocked (if user provided)
  my %blocked_users = ();
  if ($user && $user->{user_id}) {
    my $block_csr = $this->{db}->sqlSelectMany(
      'ignore_node',
      'messageignore',
      'messageignore_id=' . int($user->{user_id})
    );
    while (my ($blocked_id) = $block_csr->fetchrow) {
      $blocked_users{$blocked_id} = 1;
    }
    $block_csr->finish;
  }

  # During Halloween, a sender in costume is shown by their costume (still linking to them).
  my $halloween = $this->inHalloweenPeriod();
  my %costume;

  while (my $row = $csr->fetchrow_hashref)
  {
    # Skip messages from blocked users
    next if $blocked_users{$row->{author_user}};

    my $message = $this->message_json_structure($row);
    if ($halloween) {
      my $author_id = int($row->{author_user} || 0);
      $costume{$author_id} //= $this->costume_name($this->{db}->getNodeById($author_id));
      $message->{author_user}{costume} = $costume{$author_id} if length $costume{$author_id};
    }
    push @$records, $message;
  }

  return $records;
}

sub sendPrivateMessage
{
  my ($this, $author, $recipients, $message, $options) = @_;

  $options ||= {};

  # Validate inputs
  return {success => 0, error => 'No message provided'} unless defined $message && length($message);
  return {success => 0, error => 'No author provided'} unless defined $author && $author->{user_id};
  return {success => 0, error => 'No recipients provided'} unless defined $recipients;

  # Clean message whitespace
  $message = $this->messageCleanWhitespace($message);
  return {success => 0, error => 'Message only contains whitespace'} unless length($message);

  # Normalize recipients to array
  my @recipient_list = ();
  if (ref($recipients) eq 'ARRAY') {
    @recipient_list = @$recipients;
  } else {
    @recipient_list = ($recipients);
  }

  my @sent_to = ();
  my @errors = ();

  foreach my $recip (@recipient_list) {
    # Resolve recipient to a fully-loaded node hashref. Three forms accepted:
    #   * integer node_id (cool.pm-style: pass $writeup->author_user)
    #   * full hashref already loaded from DB
    #   * stub hashref like { user_id => N } (sanctify.pm-style)
    #   * string title (legacy /msg parsing)
    # The defensive re-fetch on stubs is critical: without it, system-bot
    # callers that build { user_id => N } and pass it in silently bypass
    # message_forward_to because the stub has no such field. See #4142.
    my $recipient_node;
    if (ref($recip) eq 'HASH') {
      # If the hashref doesn't carry message_forward_to (i.e., it wasn't
      # round-tripped through getNodeById), re-fetch by id so forwarding +
      # ignore checks see the real columns.
      if (!exists $recip->{message_forward_to}
          && ($recip->{user_id} || $recip->{node_id})) {
        $recipient_node =
          $this->{db}->getNodeById($recip->{user_id} || $recip->{node_id});
      } else {
        $recipient_node = $recip;
      }
    }
    elsif (defined $recip && $recip =~ /^\d+$/) {
      # Bare numeric node id.
      $recipient_node = $this->{db}->getNodeById($recip);
    }
    else {
      my $name = $recip;
      my $name_with_spaces = $name;
      $name_with_spaces =~ s/_/ /g;

      # Try lookups in order: user (original), user (with spaces), usergroup (original), usergroup (with spaces)
      $recipient_node = $this->{db}->getNode($name, 'user');
      $recipient_node = $this->{db}->getNode($name_with_spaces, 'user') unless $recipient_node;
      $recipient_node = $this->{db}->getNode($name, 'usergroup') unless $recipient_node;
      $recipient_node = $this->{db}->getNode($name_with_spaces, 'usergroup') unless $recipient_node;
    }

    unless ($recipient_node) {
      push @errors, "Recipient not found: $recip";
      next;
    }

    # Check message forwarding
    if ($recipient_node->{message_forward_to}) {
      $recipient_node = $this->{db}->getNodeById($recipient_node->{message_forward_to});
      unless ($recipient_node) {
        push @errors, "Forward target not found for $recip";
        next;
      }
    }

    # Handle usergroup messages
    if ($recipient_node->{type}{title} eq 'usergroup') {
      my $result = $this->sendUsergroupMessage($author, $recipient_node, $message, $options);
      if ($result->{success}) {
        push @sent_to, @{$result->{sent_to}};
        # Track users who blocked the sender within the usergroup
        if ($result->{blocked_by} && @{$result->{blocked_by}}) {
          foreach my $blocked_user (@{$result->{blocked_by}}) {
            push @errors, "$blocked_user is ignoring you";
          }
        }
      } else {
        push @errors, $result->{error};
      }
      next;
    }

    # Check if recipient is ignoring sender
    if ($this->userIgnoresMessagesFrom($recipient_node->{user_id}, $author->{user_id})) {
      push @errors, "$recipient_node->{title} is ignoring you";
      next;
    }

    # Check online-only restriction
    if ($options->{online_only}) {
      my $is_online = $this->{db}->sqlSelect('COUNT(*)', 'room', "member_user=$recipient_node->{user_id}");
      unless ($is_online) {
        # Check if they want offline ONO messages
        my $recip_vars = $this->getVars($recipient_node);
        unless ($recip_vars->{getofflinemsgs}) {
          next; # Skip this recipient
        }
      }
    }

    # Prepare message text
    my $msgtext = $message;
    if ($options->{online_only}) {
      $msgtext = "OnO: $msgtext";
    }
    if ($options->{about_node}) {
      $msgtext = "re [$options->{about_node}]: $msgtext";
    }

    # Insert inbox message (for recipient)
    $this->{db}->sqlInsert('message', {
      msgtext => $msgtext,
      author_user => $author->{user_id},
      for_user => $recipient_node->{user_id},
      for_usergroup => $options->{for_usergroup} || 0,
      archive => 0
    });

    # Insert outbox message (for sender) into message_outbox table
    # This matches the legacy behavior from Everything::Delegation::htmlcode
    $this->{db}->sqlInsert('message_outbox', {
      msgtext => $msgtext,
      author_user => $author->{user_id},
      archive => 0
    });

    push @sent_to, $recipient_node->{title};
  }

  if (@sent_to) {
    return {
      success => 1,
      sent_to => \@sent_to,
      errors => (@errors ? \@errors : undef)
    };
  } else {
    return {
      success => 0,
      error => 'No messages sent',
      errors => \@errors
    };
  }
}

sub sendUsergroupMessage
{
  my ($this, $author, $usergroup, $message, $options) = @_;

  $options ||= {};

  # Check if author is member of usergroup. System/bot senders (e.g. Virgil
  # posting maintenance notifications to a group it does not belong to) pass
  # bypass_membership: they are not members but are authorized to notify the
  # group. The legacy htmlcode path gated this on the *acting* user, who was
  # always a member in those call paths, so this preserves that behavior without
  # threading the acting user through the system-message callers.
  unless ($options->{bypass_membership} || $this->inUsergroup($author, $usergroup)) {
    return {success => 0, error => "You are not a member of $usergroup->{title}"};
  }

  # Get all members of usergroup
  my @members = @{$this->{db}->selectNodegroupFlat($usergroup)};

  # Get list of users ignoring this usergroup
  my $csr = $this->{db}->sqlSelectMany('messageignore_id', 'messageignore',
    'ignore_node='.$usergroup->{node_id});
  my %ignores = ();
  while (my ($ig) = $csr->fetchrow) {
    $ignores{$ig} = 1;
  }
  $csr->finish;

  # Filter out users who are ignoring the usergroup
  @members = grep { !exists($ignores{$_->{user_id}}) } @members;

  # Check for users who are ignoring the author individually (for usergroup messages)
  my @blocked_by_members = ();
  my @unblocked_members = ();
  foreach my $member (@members) {
    if ($this->userIgnoresMessagesFrom($member->{user_id}, $author->{user_id})) {
      push @blocked_by_members, $member;
    } else {
      push @unblocked_members, $member;
    }
  }
  @members = @unblocked_members;

  # Handle online-only restriction
  if ($options->{online_only}) {
    my %onlines = ();
    my $room_csr = $this->{db}->sqlSelectMany('member_user', 'room', '', '');
    while (my ($user_id) = $room_csr->fetchrow) {
      $onlines{$user_id} = 1;
    }
    $room_csr->finish;

    @members = grep {
      my $is_online = $onlines{$_->{user_id}};
      if (!$is_online) {
        my $vars = $this->getVars($_);
        $is_online = $vars->{getofflinemsgs};
      }
      $is_online;
    } @members;
  }

  # Prepare message text
  my $msgtext = $message;
  if ($options->{online_only}) {
    $msgtext = "OnO: $msgtext";
  }

  # Send to all members (deduplicate by user_id)
  my %sent = ();
  my @sent_to = ();
  foreach my $member (@members) {
    next if $sent{$member->{user_id}};

    $this->{db}->sqlInsert('message', {
      msgtext => $msgtext,
      author_user => $author->{user_id},
      for_user => $member->{user_id},
      for_usergroup => $usergroup->{node_id},
      archive => 0
    });

    $sent{$member->{user_id}} = 1;
    push @sent_to, $member->{title};
  }

  # Check if usergroup itself should get archive copy
  if ($this->getParameter($usergroup->{node_id}, 'allow_message_archive')) {
    $this->{db}->sqlInsert('message', {
      msgtext => $msgtext,
      author_user => $author->{user_id},
      for_user => $usergroup->{node_id},
      for_usergroup => $usergroup->{node_id},
      archive => 0
    });
  }

  # Insert outbox message (one entry for all recipients)
  # This matches the legacy behavior from Everything::Delegation::htmlcode
  if (@sent_to) {
    $this->{db}->sqlInsert('message_outbox', {
      msgtext => $msgtext,
      author_user => $author->{user_id},
      archive => 0
    });
  }

  return {
    success => 1,
    sent_to => \@sent_to,
    blocked_by => [map { $_->{title} } @blocked_by_members]
  };
}

sub processDiceRoll
{
  my ($this, $roll_string) = @_;

  return {success => 0, error => 'No dice roll specified'} unless defined $roll_string && length($roll_string);

  # Remove spaces from roll string
  $roll_string =~ s/\s//g;

  # Parse dice notation: XdY[+/-Z][keepN]
  # Examples: 3d6, 2d20+5, 4d6keep3, 1d100-10
  unless ($roll_string =~ m/((\d+)d(-?\d+)(([\+-])(\d+))?(keep(\d+))?)/i) {
    return {
      success => 0,
      error => 'Invalid format',
      message => '/rolls poorly, format: 3d6&#91;+1&#93;'
    };
  }

  my $dice_count = int($2);
  my $dice_sides = int($3);
  my $modifier_sign = $5;  # + or -
  my $modifier_value = $6;
  my $dice_kept = int($8 || 0);

  # Validate dice count
  if ($dice_count > 1000) {
    return {
      success => 0,
      error => 'Too many dice',
      message => '/rolls too many dice and makes a mess.'
    };
  }

  # Validate dice sides
  if ($dice_sides < 0) {
    return {
      success => 0,
      error => 'Negative dice sides',
      message => '/rolls anti-dice, keep them away from the normal dice please.'
    };
  }

  # If no "keep" specified or invalid keep value, keep all dice
  if ($dice_kept <= 0 || $dice_kept > $dice_count) {
    $dice_kept = $dice_count;
  }

  my @dice = ();
  my $total = 0;

  # Roll the dice (unless zero-sided dice)
  unless ($dice_sides == 0) {
    for (my $i = 0; $i < $dice_count; $i++) {
      push @dice, int(rand($dice_sides)) + 1;
    }

    # Sort dice in descending order (for "keep highest" mechanics)
    @dice = reverse sort { $a <=> $b } @dice;

    # Sum the kept dice
    for (my $i = 0; $i < $dice_kept; $i++) {
      $total += $dice[$i];
    }
  }

  # Apply modifier
  if (defined $modifier_sign && defined $modifier_value) {
    if ($modifier_sign eq '+') {
      $total += $modifier_value;
    } elsif ($modifier_sign eq '-') {
      $total -= $modifier_value;
    }
  }

  return {
    success => 1,
    roll_notation => $1,  # Original matched notation
    total => $total,
    dice => \@dice,
    message => "/rolls $1 &rarr; $total"
  };
}

sub is_tls
{
  my ($this) = @_;
            
  if(defined $ENV{HTTP_X_FORWARDED_PROTO})
  {
    return ($ENV{HTTP_X_FORWARDED_PROTO} eq "https")?(1):(0); 
  }

  return $ENV{HTTPS};
}

sub get_bookmarks
{
  my ($this, $user) = @_;

  my $user_id = $user->{node_id};
  return [] unless $user_id;

  my $linktype=$this->{db}->getId($this->{db}->getNode('bookmark', 'linktype'));
  # Order by food (custom ordering) first, then by title for bookmarks without custom order
  my $sqlstring = "from_node=$user_id and linktype=$linktype ORDER BY food ASC, title ASC";

  my $csr = $this->{db}->sqlSelectMany('to_node, title, food,
    UNIX_TIMESTAMP(createtime) AS tstamp',
    'links JOIN node ON to_node=node_id',
    $sqlstring);

  my $bookmarks;
  while(my $row = $csr->fetchrow_hashref)
  {
    push @$bookmarks, $this->node_json_reference($row->{to_node});
  }

  return $bookmarks;
}

sub delete_bookmark
{
  my ($this, $user, $link) = @_;

  my $user_id = $user->{node_id};
  my $linktype=$this->{db}->getId($this->{db}->getNode('bookmark', 'linktype'));

  return $this->{db}->sqlDelete('links',
    "from_node=$user_id 
    AND to_node=$$link{node_id}
    AND linktype=$linktype");
}

# These two are wrapper functions to get us to a state where eventually NodeBase will return an object. Once that is the case these
# can be made passthroughs
#
sub node_by_name
{
  my ($this, $title, $type) = @_;

  return unless defined($title) and defined($type);
  return unless $title ne "" and $type ne "";

  my $node = $this->{db}->getNode($title, $type);

  return unless $node;
  return $this->get_blessed_node($node);
}

sub node_by_id
{
  my ($this, $id) = @_;
  my $node = $this->{db}->getNodeById($id);

  # getNodeById echoes back the magic sentinels -- e.g. getNodeById(-1) returns
  # the scalar -1 (the superuser sentinel), not a node hashref. Anything that
  # isn't a real node hashref resolves to nothing here so callers get a clean
  # "no such node" instead of a strict-refs die downstream (#4142 bookmark path).
  unless (ref($node) eq 'HASH') {
    $this->devLog("node_by_id: getNodeById returned no node hashref for id " . ($id // 'undef'));
    return;
  }
  return $this->get_blessed_node($node);
}

sub get_blessed_node
{
  my ($this, $node) = @_;

  # Only real node hashrefs can be blessed. Guard against the getNodeById
  # sentinels (-1 superuser, etc.) and any other non-hashref reaching here
  # directly, which would otherwise die under strict refs (#4142).
  unless (ref($node) eq 'HASH') {
    $this->devLog("get_blessed_node: called with non-hashref node (" . (defined($node) ? "'$node'" : 'undef') . ")");
    return;
  }

  # Ensure node has a valid type before looking up the class
  my $type_ref = ref($node->{type});
  my $type_title;

  if ($type_ref eq 'HASH') {
    $type_title = $node->{type}->{title};
  }

  # Handle self-referential nodetypes (node 1 where type_nodetype == node_id)
  # In this case, the type field might be the same hashref as the node itself
  if (!$type_title && $node->{type_nodetype} && $node->{type_nodetype} == $node->{node_id}) {
    # This node IS its own type (e.g., nodetype nodetype)
    $type_title = $node->{title};
  }

  unless ($type_title) {
    $this->devLog("get_blessed_node: node $node->{node_id} has no type or type title (type_ref=$type_ref)");
    return;
  }

  if(my $class = $Everything::FACTORY->{node}->available($type_title))
  {
    return $class->new($node);
  }

  $this->devLog("get_blessed_node: no class available for type '$type_title' (node $node->{node_id})");
  return;
}

sub node_new
{
  my ($this, $type) = @_;
  
  if(my $class = $Everything::FACTORY->{node}->available($type))
  {
    return $class->new({});
  }

  return;
}

# Used in [Recent Registry Entries] and registry_display_page
sub parseAsPlainText{
  my ($this, $text) = @_;
  $text = $this->parseLinks($this->breakTags($this->htmlScreen($text)));
  return $text;
}

# Used by debatecomment_atom_page
sub getCommentChildren
{
  my ($this, @gr) = @_;
  my @comments = ();
  foreach (@gr)
  {
    my $item = $_;
    my $child = $this->{db}->getNodeById($item);
    push (@comments, $item);
    my $group = $$child{'group'};
    my @children = $this->getCommentChildren(@$group);
    foreach (@children)
    {
      push (@comments, $_);
    }
  }
  return @comments;
}

sub plugin_table
{
  my ($this, $plugin_type) = @_;

  my $plugins = {};
  foreach my $plugin (@{$Everything::FACTORY->{lc($plugin_type)}->all})
  {
    $plugins->{$plugin} = $Everything::FACTORY->{lc($plugin_type)}->available($plugin)->new();
  }
  return $plugins;
}

sub newnodes
{
  my ($this, $count, $include_hidden) = @_;

  # int() the count -- it interpolates straight into LIMIT below. Callers (the
  # /api/newnodes endpoint) already clamp, but this is the last line of defense
  # against a non-numeric count reaching the query (#4537).
  $count = int($count || 0);

  my $notnew = "";
  $notnew = "notnew=0" unless $include_hidden;
  my $csr = $this->{db}->sqlSelectMany("writeup_id","writeup",$notnew,"ORDER BY publishtime DESC LIMIT $count");

  my $nodes = [];
  while(my $row = $csr->fetchrow_arrayref)
  {
    my $id = $row->[0];
    push @$nodes, $this->node_by_id($id);
  }

  return $nodes;
}

sub can_action
{
  my ($this, $node, $action) = @_;

  my $disallowed = $this->{db}->getNodeParam($node, "disable_$action") || $this->{db}->getNodeParam($node->{type}, "disable_$action") || 0;
  my $overridden = $this->{db}->getNodeParam($node, "override_disable_$action") || 0;

  return 0 if $disallowed and not $overridden;
  return 1;
}

sub can_bookmark
{
  my ($this, $node) = @_;

  return $this->can_action($node, "bookmark");
}

sub can_edcool
{
  my ($this, $node) = @_;
  return $this->can_action($node, "cool");
}

sub can_category_add
{
  my ($this, $node) = @_;
  return $this->can_action($node, "category");
}

sub can_weblog
{
  my ($this, $node) = @_;
  return $this->can_action($node, "weblog");
}

# Originally in [Sign Up]
sub is_username_taken
{
  my ($this, $username) = @_;
  my $blocked_types = ['user', 'usergroup' , 'nodetype', 'fullpage', 'document', 'superdoc', 'superdocnolinks', 'restricted_superdoc'];

  foreach my $type (@$blocked_types)
  {
    my $x = $this->{db}->getNode($username, $type);
    return $x if $x;
  }

  return unless $username =~ /( |_)/;

  my $other = $1 eq ' ' ? '_' : ' ';
  $username =~ s/[ _]/$other/g;

  foreach my $type (@$blocked_types)
  {
    my $x = $this->{db}->getNode($username, $type);
    return $x if $x;
  }

  return;
}

# Originally in [Sign up]
sub is_ip_blacklisted
{
  my ($this, $ip) = @_;
  my $db  = $this->{db};
  my $qip = $db->quote($ip);

  # Single-IP bans expire after blacklist_interval (this path also holds the auto-added
  # smite-spammer entries). An exact, unexpired match wins.
  my $single = $db->sqlSelect('ipblacklist_ipaddress', 'ipblacklist',
    "ipblacklist_ipaddress = $qip" .
    " AND ipblacklist_timestamp > DATE_SUB(NOW(), INTERVAL " . $this->{conf}->blacklist_interval . ")");
  return $single if $single;

  # CIDR-range bans (#4465). Restored from the old `check_blacklist` htmlcode that was the
  # original [Sign up] gate but got dropped when signup moved to Everything::API::signup +
  # this single-IP-only function -- so range blocks added via the IP Blacklist tool have
  # not actually blocked anything since. Range bans are deliberate netblock blocks, so
  # (like the old code) they do NOT expire. INET_ATON returns NULL for non-IPv4 input, so a
  # malformed $ip simply matches nothing -- keeping this safe for arbitrary input.
  my $range = $db->sqlSelect("CONCAT(INET_NTOA(min_ip), ' - ', INET_NTOA(max_ip))", 'ipblacklistrange',
    "INET_ATON($qip) BETWEEN min_ip AND max_ip");
  return $range if $range;

  return;
}

# Originally in [Sign up]
sub is_email_in_locked_account
{
  my ($this, $email) = @_;
  my $user_id = $this->{db}->sqlSelect("user_id", "user", "email = " . $this->{db}->quote($email) . " AND acctlock != ''");
  return unless $user_id;
  return $this->{db}->getNodeById($user_id);
}

# Originally in [Sign up]
# Longest username an account can have (user.nick is varchar(20)).
sub max_username_length { return 20 }

# Which rule a new username breaks, as a code, or '' if it's fine (#4693). The sign up form
# (react/utils/usernameRules.js) checks the same rules in the same order and words each code.
my %USERNAME_PROBLEM_MESSAGES = (
  empty            => 'Username is required',
  too_long         => 'Usernames can be at most 20 characters',
  bad_characters   => q{Usernames can't contain [ ] < > & { } | / or \\},
  no_letters       => 'Usernames need at least one letter or number',
  edge_space       => q{Usernames can't start or end with a space},
  double_space     => q{Usernames can't have two spaces in a row},
  mixed_separators => q{Usernames can't mix spaces and underscores},
);

sub username_problem
{
  my ($this, $username) = @_;
  $username //= '';
  return 'empty' if $username eq '';
  return 'too_long' if length($username) > $this->max_username_length;
  return 'bad_characters' if $username =~ /[\[\]<>&{}|\/\\]/;
  return 'no_letters' if $username =~ /^\W+$/;
  return 'edge_space' if $username =~ /^\s|\s$/;
  return 'double_space' if $username =~ /\s\s/;
  return 'mixed_separators' if $username =~ / .*_|_.* /;
  return '';
}

sub username_problem_message
{
  my ($this, $problem) = @_;
  return $USERNAME_PROBLEM_MESSAGES{$problem // ''} // '';
}

# Longest email address an account can have: the most SMTP can deliver (RFC 5321), and what
# user.email holds (#4914). It used to hold 40, and prod cut longer addresses off silently.
sub max_email_length { return 254 }

# Longest real name an account can have (user.realname is varchar(40)).
sub max_realname_length { return 40 }

# What's wrong with an email address, as a message, or '' if it's fine. Sign up and the
# profile editor both use it; react/utils/emailRules.js mirrors it for the forms.
sub email_problem
{
  my ($this, $email) = @_;
  $email //= '';
  return 'Email addresses can be at most ' . $this->max_email_length . ' characters'
    if length($email) > $this->max_email_length;
  return 'Email does not appear to be valid' if $email !~ /.+@[\w\d.-]+\.[\w]+\z/;
  return '';
}

# The domain of an address when it's on the "known spam domains" setting and not on "known good
# domains", or '' (sign up and email changes refuse these; #4909 lets the setting hold dots).
sub spam_email_domain
{
  my ($this, $email) = @_;
  my $domain = lc($email // '');
  $domain =~ s/.*?@//g;
  return '' unless length $domain;
  my $spam = $this->{db}->getNode('known spam domains', 'setting');
  my $good = $this->{db}->getNode('known good domains', 'setting');
  my $spam_vars = $spam ? (Everything::getVars($spam) || {}) : {};
  my $good_vars = $good ? (Everything::getVars($good) || {}) : {};
  return (exists $spam_vars->{$domain} && !exists $good_vars->{$domain}) ? $domain : '';
}

# Confirming a new email address (#4908). A member's own change isn't stored straight away: the
# new address gets a link, and the account keeps its address until the link is followed. The
# link carries a random token; the account keeps only its SHA-256 (in user.validationkey, which
# the tomb and XML exports already treat as a credential), and the new address and the link's
# expiry in its vars. One change waits at a time; asking again replaces it.
sub email_change_valid_hours { return 48 }

# Why an account can't move to an address, or undef if it can: { code, message, reason }. The
# checks sign up makes: format and length, the spam domain setting, a locked account's address.
# The message is what the member sees; reason (for the security log) says which check refused.
sub email_change_problem
{
  my ($this, $email, $user) = @_;
  if (my $problem = $this->email_problem($email)) {
    return { code => 'invalid_email', message => $problem, reason => 'invalid address' };
  }
  my $refused = q{That email address can't be used. Please contact support if you need help.};
  if (my $domain = $this->spam_email_domain($email)) {
    return { code => 'email_spam', message => $refused, reason => "spam domain $domain" };
  }
  my $locked = $this->is_email_in_locked_account($email);
  if ($locked && (!$user || $locked->{node_id} != $user->{node_id})) {
    return { code => 'email_locked', message => $refused, reason => "address of locked user [$locked->{title}\[user]]" };
  }
  return;
}

# The change waiting for confirmation, as { email, expiry }, or undef (none, or it has expired).
sub pending_email_change
{
  my ($this, $user) = @_;
  $user = $user->NODEDATA if blessed($user) && $user->can('NODEDATA');
  my $vars = Everything::getVars($user) || {};
  return unless length($vars->{pending_email} // '') && ($vars->{pending_email_expiry} // 0) > time();
  return { email => $vars->{pending_email}, expiry => int($vars->{pending_email_expiry}) };
}

# Start a change of $user's address to $email: store the pending change and send the link to the
# new address. Returns the pending change ({ email, expiry }).
sub request_email_change
{
  my ($this, $user, $email) = @_;
  $user = $user->NODEDATA if blessed($user) && $user->can('NODEDATA');
  my $DB = $this->{db};

  my $token  = $this->random_hex(32);
  my $expiry = time() + $this->email_change_valid_hours * 3600;

  my $account = $DB->getNodeById($user->{node_id}, 'force');
  $account->{validationkey} = Digest::SHA::sha256_hex($token);
  $DB->updateNode($account, -1);
  my $vars = Everything::getVars($account) || {};
  $vars->{pending_email} = $email;
  $vars->{pending_email_expiry} = $expiry;
  Everything::setVars($account, $vars);

  my $server = $this->{conf}->canonical_web_server;
  my $link = "https://$server/title/Settings?confirm_email=$token#profile";
  my $name = $this->escapeAngleBrackets($account->{title});
  my $hours = $this->email_change_valid_hours;
  $this->node2mail($email, {
    title => 'Confirm your new Everything2 email address',
    doctext => qq{<p>$name,</p>\n}
      . qq{<p>Someone, hopefully you, asked to change the email address of the account $name at $server to this address. }
      . qq{To confirm it, follow this link and sign in if asked:</p>\n}
      . qq{<p><a href="$link">$link</a></p>\n}
      . qq{<p>The link works for $hours hours. Until it's followed, the account keeps its current address. }
      . qq{If you didn't ask for this, you can ignore this message.</p>\n}
      . qq{<p>The Everything2 Staff<br>$server</p>},
  }, 1);

  return { email => $email, expiry => $expiry };
}

# Drop a waiting change, if any.
sub cancel_email_change
{
  my ($this, $user) = @_;
  $user = $user->NODEDATA if blessed($user) && $user->can('NODEDATA');
  my $DB = $this->{db};
  my $account = $DB->getNodeById($user->{node_id}, 'force');
  my $vars = Everything::getVars($account) || {};
  my $had = exists $vars->{pending_email};
  delete @$vars{qw(pending_email pending_email_expiry)};
  Everything::setVars($account, $vars) if $had;
  if (length($account->{validationkey} // '')) {
    $account->{validationkey} = '';
    $DB->updateNode($account, -1);
  }
  return $had;
}

# Follow a confirmation link as $user: move the account to the waiting address when $token is
# the one sent for it. The address is checked again (the spam setting or a lock may have changed
# since), the old address gets a notice, and the link stops working. Returns
# { state => 'confirmed', old, email } or { state => 'none'|'expired'|'invalid'|'refused', ... }.
sub confirm_email_change
{
  my ($this, $user, $token) = @_;
  $user = $user->NODEDATA if blessed($user) && $user->can('NODEDATA');
  my $DB = $this->{db};
  my $account = $DB->getNodeById($user->{node_id}, 'force');
  my $vars = Everything::getVars($account) || {};

  return { state => 'none' } unless length($vars->{pending_email} // '');
  my $stored = $account->{validationkey} // '';
  return { state => 'invalid' }
    unless length($token // '') && $token =~ /\A[0-9a-f]{64}\z/
      && length($stored) && Digest::SHA::sha256_hex($token) eq $stored;
  if (($vars->{pending_email_expiry} // 0) <= time()) {
    $this->cancel_email_change($account);
    return { state => 'expired' };
  }

  my $email = $vars->{pending_email};
  if (my $problem = $this->email_change_problem($email, $account)) {
    $this->cancel_email_change($account);
    return { state => 'refused', code => $problem->{code}, message => $problem->{message}, reason => $problem->{reason} };
  }

  my $old = $account->{email} // '';
  $account->{email} = $email;
  $account->{validationkey} = '';
  $DB->updateNode($account, -1);
  delete @$vars{qw(pending_email pending_email_expiry)};
  Everything::setVars($account, $vars);

  if (length $old && lc($old) ne lc($email)) {
    my $server = $this->{conf}->canonical_web_server;
    my $name = $this->escapeAngleBrackets($account->{title});
    $this->node2mail($old, {
      title => 'Your Everything2 email address was changed',
      doctext => qq{<p>$name,</p>\n}
        . qq{<p>The email address of the account $name at $server was just changed, and this address will no longer get its mail. }
        . qq{If you didn't make this change, please write to accounthelp\@everything2.com.</p>\n}
        . qq{<p>The Everything2 Staff<br>$server</p>},
    }, 1);
  }

  return { state => 'confirmed', old => $old, email => $email };
}

sub create_user
{
  my ($this, $username, $pass, $email) = @_;

  return if !defined($username) || $username eq '' || length($username) > $this->max_username_length;

  my ($pwhash, $salt) = $this->saltNewPassword($pass);

  my $user = { nick => $username, email => $email, salt => $salt };

  my $validForDays = 10;

  my $params = $this->getTokenLinkParameters($user, $pass, 'activate', time() + $validForDays * 86400);
  my $link = $this->urlGen($params, 'no quotes', $this->{db}->getNode('Confirm password', 'superdoc'));

  # save token & expiry time in case we want to resend link later, and don't let user log on yet
  $user->{passwd} = $$params{token}.'|'.$$params{expiry};

  # create user
  $user = $this->{db}->insertNode($username, 'user', -1, $user);

  return if not defined($user) or "$user" eq "0";


  $this->{db}->getRef($user);
  $user->{author_user} = $user->{node_id};

  ### Save a few initial settings
  my $uservars = $this->getVars($user);
  $$uservars{'showmessages_replylink'} = 1;
  $$uservars{ipaddy} = join ',', $this->getIp();
  $$uservars{preference_last_update_time} = 1;
  $$uservars{coolsafety} = 1;
  Everything::setVars($user, $uservars);

  $this->{db}->updateNode($user, -1);

  # log ip addresses
  foreach my $ip ($this->getIp())
  {
    $this->{db}->sqlInsert("iplog", {iplog_user => $$user{user_id}, iplog_ipaddy => $ip});
  }

  return $user;
}

sub set_spam_threshold
{
  my ($this, $user, $score) = @_;

  my $uservars = $this->getVars($user);
  $uservars->{recaptcha_score} = $score;
  Everything::setVars($user, $uservars);
  
  return $this->{db}->updateNode($user, -1);
}

sub previous_years_nodes
{
  my ($this, $yearsago, $startat) = @_;

  my $limit = 'type_nodetype='.$this->{db}->getId($this->{db}->getType('writeup'))." and createtime > (CURDATE() - INTERVAL $yearsago YEAR) and createtime < ((CURDATE() - INTERVAL $yearsago YEAR) + INTERVAL 1 DAY)";

  my $cnt = $this->{db}->sqlSelect('count(*)', 'node', $limit);
  my $csr = $this->{db}->sqlSelectMany('node_id', 'node', "$limit order by createtime  limit $startat,50");

  my $nodes = [];

  while(my $row = $csr->fetchrow_arrayref())
  {
    my $n = $this->node_by_id($row->[0]);
    next unless $n;

    push @$nodes, $this->previous_years_entry($n);
  }

  return {"count" => int($cnt || 0), "nodes" => $nodes};
}

# Plain-data listing entry for one writeup on A Year Ago Today. node_by_id() returns a blessed
# Everything::Node, which the page's JSON encoder refuses (no convert_blessed) -- shipping those
# 500'd the page on any day with a match (#4579). So emit only the fields the page renders. A
# missing parent or author comes back as an Everything::Node::null object; send null for those.
sub previous_years_entry
{
  my ($this, $writeup) = @_;

  my $ref = sub {
    my ($n) = @_;
    # Ask is_null() rather than can('is_null'): every Everything::Node defines it (returning 0).
    return (!$n || $n->is_null) ? undef : { node_id => int($n->node_id), title => $n->title };
  };

  return {
    node_id    => int($writeup->node_id),
    createtime => $this->iso_date_format($writeup->createtime),
    parent     => $ref->($writeup->parent),
    author     => $ref->($writeup->author),
  };
}

sub sns_notify
{
  my ($this, $topicname, $subject, $message) = @_;

  # Suppress DIE handler for Paws calls - internal eval errors shouldn't trigger global handler
  local $SIG{__DIE__} = sub { };

  my $sns = eval { Paws->service('SNS', 'region' => $this->{conf}->current_region) };
  return unless $sns;

  my $topics = eval { $sns->ListTopics };
  return unless $topics && $topics->Topics;

  my $matching_topic_arn;
  foreach my $topic(@{$topics->Topics})
  {
    if($topic->TopicArn =~ /$topicname$/)
    {
      $matching_topic_arn = $topic->TopicArn;
      last;
    }
  }
  return unless defined $matching_topic_arn;
  return eval { $sns->Publish(Message => $message, Subject => $subject, TopicArn => $matching_topic_arn) };
}

sub sitemap_batches
{
  my ($this) = @_;

  # All non-empty e2nodes, users who have logged in, and all writeups
  my $csr = $this->{db}->{dbh}->prepare("select node_id from (select e2node_id as node_id from (select e.e2node_id,count(*) as nodecnt from e2node e left join nodegroup n on e.e2node_id=n.nodegroup_id group by node_id) a where nodecnt > 0 UNION DISTINCT select w.writeup_id as node_id from writeup w UNION DISTINCT select u.user_id as node_id from user u where u.lasttime > 0) z order by node_id ASC");

  my $batches = [];
  my $batch;
  my $batch_size = 50000;

  $csr->execute;
  while(my $row = $csr->fetchrow_arrayref)
  {
    push @$batch, $row->[0];
    if(scalar(@$batch) == $batch_size)
    {
      push @$batches, $batch;
      $batch = [];
    }
  }

  # Flush the final partial batch -- otherwise the last <50000 node_ids (the most
  # recently created content, exactly what crawlers most want) are dropped from the
  # sitemap entirely. Also means a corpus smaller than one batch still produces output.
  push @$batches, $batch if $batch and scalar(@$batch) > 0;

  return $batches;
}

sub sitemap_batch_xml
{
  my ($this, $batch) = @_;

  my $xg = Everything::XML::generator(':pretty');
  my $sitemap_file = qq|<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">|;

  foreach my $node_id (@$batch)
  {
    my $N = $this->{db}->getNodeById($node_id);
    my $edittime;
    next unless defined $N->{type}{title};

    if($N->{type}{title} eq "writeup")
    {
      $edittime = $this->writeup_edittime($N);
    }elsif($N->{type}{title} eq "e2node"){
      my $edittimes = [];
      next unless defined $N->{group};
      next if scalar(@{$N->{group}}) == 0;
      foreach my $writeupnode(@{$N->{group}})
      {
        my $thisnode = $this->{db}->getNodeById($writeupnode);
        next unless $thisnode;
        push @$edittimes, $this->writeup_edittime($thisnode);
        undef $thisnode;
      }

      next unless $edittimes;

      $edittimes = [sort {$b cmp $a} @$edittimes];
      $edittime = $edittimes->[0];
      undef $edittimes;
    }elsif($N->{type}{title} eq "user"){
      $edittime = $N->{lasttime};
      if($edittime =~ /0000-00-00/)
      {
        # User never logged in
        next;
      }
    }

    next unless $edittime;
    # Drop time portion
    $edittime =~ s/ .*//g;
    $sitemap_file .= $xg->url(
      $xg->loc($this->{conf}->site_url.$this->urlGenNoParams( $N , 'noQuotes' )),
      defined($edittime)?($xg->lastmod($edittime)):(undef))."\n";
  }

  $sitemap_file .= "</urlset>";
  return $sitemap_file
}

sub sitemap_index
{
  my ($this, $indexes) = @_;

  my $xg = Everything::XML::generator(':pretty');
  my $indexfile = qq|<?xml version="1.0" encoding="UTF-8"?>
<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">|;

  foreach my $index (1..$indexes)
  {
    my $thistime = [localtime()];
    my $thistimestring = ($thistime->[5]+1900)."-".sprintf('%02d',$thistime->[4]+1)."-".sprintf('%02d',$thistime->[3]);
    $indexfile.=$xg->sitemap($xg->loc($this->{conf}->site_url."/sitemap/".($index).".xml"), $xg->lastmod($thistimestring))."\n";
  }

  $indexfile .= "</sitemapindex>";

  return $indexfile;
}

sub writeup_edittime
{
  my ($this, $N) = @_;

  my $edittime = $N->{edittime};
  if($edittime =~ /0000-00-00/)
  {
    $edittime = $N->{createtime};
  }
  return $edittime;
}

# Public URL of a homenode image from the user's imgsrc ("/name", or "/name?v=<upload time>"
# since #4643: the version changes the URL on each upload so browsers don't keep the old one).
sub homenode_image_url
{
  my ($this, $imgsrc) = @_;
  return '' unless defined $imgsrc && length $imgsrc;
  $imgsrc = "/$imgsrc" unless $imgsrc =~ m{^/};
  return 'https://s3-us-west-2.amazonaws.com/' . $this->{conf}->homenode_image_host . $imgsrc;
}

# One JSON line on stderr for an operational event worth seeing later (not an error):
# CloudWatch in production (Starman's stderr), /tmp/development.log in development. Keys are
# sorted so lines are greppable. Use warn (-> e2-app-errors) for real failures instead.
sub log_event
{
  my ($this, $event, $fields) = @_;
  my $entry = { event => $event, time => scalar(gmtime()) . ' UTC', %{ $fields || {} } };
  my $line = eval { JSON->new->canonical->utf8->encode($entry) } // qq({"event":"$event","error":"unencodable"});
  print STDERR "E2EVENT $line\n";
  return;
}

sub global_warn_handler
{
  my ($this, $warning) = @_;
  return if $this->_warning_is_suppressed($warning);
  $this->devLog("Sent warning: $warning");
  return $this->send_cloudwatch_event("warning", $warning || "");
}

# Benign third-party library warnings we deliberately do NOT surface as app
# warnings: they originate entirely inside a library (no app frame, nothing our
# code passes them), so they are non-actionable noise on the uninitialized bus.
# Currently just Starman's chunked-input reader, which checks an uninitialized
# {inputbuf} ("inputbuf ne ''") on some bodyless requests. Our own
# uninitialized-value warnings (at /var/everything/...) are unaffected.
sub _warning_is_suppressed
{
  my ($this, $warning) = @_;
  return 0 unless defined $warning;
  return 1 if $warning =~ m{^Use of uninitialized value.* at \S*Starman/Server\.pm line \d+};
  return 0;
}

sub global_die_handler
{
  my ($this, $error) = @_;

  # Don't log errors that are inside eval blocks - they'll be caught
  # $^S is true when we're inside an eval, undef during compilation,
  # and false when we're at runtime outside any eval
  return if $^S;

  $this->devLog("Sent error: $error");
  return $this->send_cloudwatch_event("error", $error || "");
}

# Everything::ServerErrorLog's line for a 5xx response. The request it describes may have failed
# before these globals were set for it, and an event would add their form fields to the line, so
# they are left out.
sub log_server_error
{
  my ($this, $line) = @_;

  local $Everything::HTML::USER    = undef;
  local $Everything::HTML::REQUEST = undef;
  local $Everything::HTML::NODE    = undef;
  $this->devLog($line);
  return $this->send_cloudwatch_event("error", $line);
}

sub send_cloudwatch_event
{
  my ($this, $eventtype, $eventdetail) = @_;

  if($this->{conf}->is_production)
  {
    # Suppress DIE handler for Paws calls - internal eval errors shouldn't trigger global handler
    local $SIG{__DIE__} = sub { };

    my $events = eval { Paws->service('CloudWatchEvents', "region" => $this->{conf}->current_region) };
    return unless $events;  # Silently fail if Paws can't initialize

    my $detail = {"type" => $eventtype, "message" => $eventdetail, "callstack" => [$this->getCallStack]};

    # Add build ID for correlating errors with code versions
    $detail->{build_id} = $this->{conf}->last_commit || 'unknown';
    $detail->{build_id_short} = $this->{conf}->last_commit_short || 'unknown';

    if(defined($Everything::HTML::USER))
    {
      $detail->{user} = $Everything::HTML::USER->{title};
    }

    if(defined($Everything::HTML::REQUEST))
    {
      $detail->{url} = $Everything::HTML::REQUEST->url;
      $detail->{request_method} = $Everything::HTML::REQUEST->request_method;
      $detail->{params} = $Everything::HTML::REQUEST->truncated_params;
    }

    if(defined($Everything::HTML::NODE)){
      $detail->{node_id} = $Everything::HTML::NODE->{node_id};
      $detail->{title} = $Everything::HTML::NODE->{title};
    }

    my $eventbus = 'com.everything2.errors';
    $eventbus = 'com.everything2.uninitialized' if $detail->{message} =~ /^Use of uninitialized value/;

    my $resp = eval {
      $events->PutEvents(Entries => [{
        EventBusName => $eventbus,
        Detail => JSON->new->utf8->encode($detail),
        Source => "e2.webapp",
        DetailType => 'E2 Application Error'
      }])
    };
    return $resp;
  }
  return;
}

sub chatterbox_cleanup
{
  my ($this) = @_;

  my $expireInSeconds = $this->{conf}->chatterbox_cleanup_threshold;

  my $messageSaveSQL = qq|
    INSERT INTO publicmessages
    (message_id, msgtext, tstamp, author_user)
    SELECT message_id, msgtext, tstamp, author_user
      FROM message
      WHERE TIMESTAMPADD(SECOND, -$expireInSeconds, NOW()) > tstamp
        AND for_user = 0
      ORDER BY tstamp ASC
    ON DUPLICATE KEY UPDATE
      publicmessages.tstamp = message.tstamp|;

  $this->{db}->{dbh}->do($messageSaveSQL);

  return $this->{db}->sqlDelete("message", "for_user=0 AND TIMESTAMPADD(SECOND, -$expireInSeconds, NOW()) > tstamp");

}

sub level_factor_recalculate
{
  my ($this) = @_;

  my $hrstats = $this->{db}->getNode("hrstats", "setting");
  my $hrv = Everything::getVars($hrstats);
  $$hrv{mean} =sprintf("%.4f", $this->{db}->sqlSelect("AVG(merit)", "user", "numwriteups>=25"));
  $$hrv{stddev} = sprintf("%.4f",$this->{db}->sqlSelect("STD(merit)","user", "numwriteups>=25"));
  Everything::setVars($hrstats, $hrv);
  return $this->{db}->updateNode($hrstats, -1);
}

sub global_iqm_recalculate
{
  my ($this) = @_;
  my $csr = $this->{db}->sqlSelectMany("node_id, reputation, author_user", "node", "type_nodetype=".$this->{db}->getId($this->{db}->getType('writeup')));
  my $root = $this->{db}->getNode("root","user");

  my $reps = undef;
  my $totalwus = $this->{db}->sqlSelect("count(*)", "node", "type_nodetype=".$this->{db}->getId($this->{db}->getType('writeup')));
  my $totalusrs = $this->{db}->sqlSelect("count(*)", "node", "type_nodetype=".$this->{db}->getId($this->{db}->getType('user')));

  while(my $row = $csr->fetchrow_hashref())
  {
    $$reps{$$row{author_user}}{$$row{reputation}} ||= 0;
    $$reps{$$row{author_user}}{$$row{reputation}}++;
  }

  foreach(keys %$reps)
  {
    my $uid = $this->{db}->getNodeById($_);
    next unless $uid;
    my $temp = $$reps{$$uid{user_id}};
    my %rephash = %$temp;
    my $count = 0;
    $count+= $rephash{$_} foreach(keys %rephash);

    my @replist = sort {$a <=> $b} keys(%rephash);

    my $reptally = 0;
    my $ncount = 0;
    my $cursor = 0;
    #  $skip is the number of nodes (may be fractional) in a quartile.
    my $skip = $count / 4;

    foreach (@replist) {
      if ($cursor >= $skip && $cursor + $rephash{$_} + $skip <= $count) {
        $reptally += $_ * $rephash{$_};
        $ncount += $rephash{$_};
        $cursor += $rephash{$_};
      } elsif ($cursor < $skip) {
        if ($cursor + $rephash{$_} < $skip) {
          $cursor += $rephash{$_};
        } else {
          $reptally += $_ * ($rephash{$_} - ($skip - $cursor));
          $ncount += $rephash{$_} - ($skip - $cursor);
          $cursor += $rephash{$_};
        }
      } elsif ($cursor + $skip < $count) {
        $reptally += $_ * ($count - ($cursor + $skip));
        $ncount += $count - ($cursor + $skip);
        $cursor += $rephash{$_};
      }
    }

    my $IQM = $reptally / $ncount;

    $this->{db}->sqlDelete("newstats", "newstats_id=$$uid{user_id}");
    $this->{db}->sqlInsert("newstats", {'newstats_id' => $$uid{user_id}, 'newstats_iqm' => $IQM});

    $$uid{merit} = $IQM;
    $this->{db}->updateNode($uid, -1);
  }

  return $this->level_factor_recalculate;
}

sub clean_old_rooms
{
  my ($this) = @_;

  my $csr = $this->{db}->sqlSelectMany("roomdata_id", "roomdata", "UNIX_TIMESTAMP(lastused_date) <= ".(time()-$this->{conf}->room_cleanup_threshold));
  my %exceptions = map { $this->{db}->getNode($_, "room")->{node_id} => 1} @{$this->{conf}->always_keep_rooms};

  my @removed;
  while(my $row = $csr->fetchrow_hashref)
  {
    my $N = $this->{db}->getNodeById($row->{roomdata_id});
    next unless $N;
    next if $exceptions{$N->{node_id}};

    # Removed by the system (cron), not by a person.
    $this->{db}->nukeNode($N, -1);
    push @removed, $N->{node_id};
  }

  # Nobody stays in a room that no longer exists.
  $this->move_users_outside(@removed);

  return;
}

# Moves everyone whose in_room is one of @room_ids back outside, for rooms that no longer exist.
# Only resets in_room: it doesn't put anyone on the online list (most of them aren't online).
# Returns how many users were moved.
sub move_users_outside
{
  my ($this, @room_ids) = @_;

  @room_ids = grep { $_ > 0 } map { int($_ // 0) } @room_ids;
  return 0 unless @room_ids;

  my $in_list = join(',', @room_ids);
  my $user_ids = $this->{db}->{dbh}->selectcol_arrayref("SELECT user_id FROM user WHERE in_room IN ($in_list)") || [];
  foreach my $user_id (@$user_ids)
  {
    my $user = $this->{db}->getNodeById($user_id) or next;
    $user->{in_room} = 0;
    $this->{db}->update_node_except_balances($user, -1);
  }
  $this->{db}->sqlDelete('room', "room_id IN ($in_list)");

  return scalar(@$user_ids);
}

sub obscure_writeups
{
  my ($this) = @_;

  my $definition = $this->{db}->getNode("definition","writeuptype");
  my $webby = $this->{db}->getNode("Webster 1913","user");
  my $csr = $this->{db}->sqlSelectMany("*", "node left join writeup on node_id=writeup_id","type_nodetype=".$this->{db}->getType("writeup")->{node_id}." and reputation=0 and author_user != $webby->{node_id} and wrtype_writeuptype != $definition->{node_id} order by rand() limit 5");

  my $nodes = [];
  while(my $row = $csr->fetchrow_hashref)
  {
    if(my $node = $this->node_by_id($row->{node_id}))
    {
      push @$nodes, $node
    }
  }

  return $nodes;
}

sub get_user_nodeshells
{
  my ($this, $for_user) = @_;

  my $csr = $this->{db}->sqlSelectMany('node_id, title,
    (select count(*) from nodegroup where nodegroup_id = e2node_id limit 1) AS groupcount'
    , 'e2node JOIN node ON e2node_id=node.node_id'
    , 'createdby_user='.$for_user->node_id
    , 'HAVING groupcount = 0',
      'ORDER BY node.title');

  my $nodeshells = [];
  while(my $row = $csr->fetchrow_hashref) {
    push @$nodeshells, {
      node_id => $row->{node_id},
      title => $row->{title}
    };
  }

  return $nodeshells;
}

sub get_user_style
{
  my ($this, $user) = @_;

  my $user_obj = Everything::Node::user->new($user);
  return $user_obj->style->id;
}

sub best_compression_type
{
  my ($this) = @_;

  # No deflate: the asset pipeline no longer uploads a deflate copy (#4602). Clients that
  # offer deflate offer gzip too in practice, and gzip serves them just as well.
  foreach my $encoding ("zstd","br","gzip")
  {
    if($ENV{HTTP_ACCEPT_ENCODING} and $ENV{HTTP_ACCEPT_ENCODING} =~ /$encoding/)
    {
      return $encoding;
    }
  }

  return;
}

sub compress_response_body
{
  my ($this) = @_;

  # Under PSGI/Starman, Apache compresses the proxied response at the edge, so the
  # app must NOT compress the body itself -- a Perl-compressed binary body gets
  # corrupted through the PSGI STDOUT byte-capture (net::ERR_CONTENT_DECODING_FAILED
  # in browsers). best_compression_type is still used by asset_uri() to pick the
  # right pre-compressed S3 CSS/JS variant (S3 can't content-negotiate), so the
  # shell links stay correct -- only the response *body* compression is disabled.
  # PSGI is the only serving mode now (#4234), so the app never compresses the
  # body -- Apache's edge compression handles it. (best_compression_type is still
  # used by asset_uri() for S3 pre-compressed variant selection.)
  return;
}

sub optimally_compress_page
{
  my ($this, $page) = @_;

  my $best_compression = $this->compress_response_body;

  $page = Encode::encode("utf8",$page);

  if(defined($best_compression))
  {
    # require-on-use: under PSGI this whole block is unreachable
    # (compress_response_body returns undef), so these XS backends never load
    # into the worker. require is idempotent (%INC-cached) -- cheap on repeat.
    if($best_compression eq "zstd")
    {
      require IO::Compress::Zstd;
      my $outpage = undef;
      IO::Compress::Zstd::zstd(\$page => \$outpage);
      $page = $outpage;
    }elsif($best_compression eq "br")
    {
      require IO::Compress::Brotli;
      $page = IO::Compress::Brotli::bro($page);
    }elsif($best_compression eq "deflate") {
      require IO::Compress::Deflate;
      my $outpage = undef;
      $page = IO::Compress::Deflate::deflate(\$page => \$outpage);
      $page = $outpage;
    }elsif($best_compression eq "gzip"){
      require Compress::Zlib;
      $page = Compress::Zlib::memGzip($page);
    }
  }

  return $page;
}

sub asset_uri
{
  my ($this, $asset) = @_;

  if(my ($ext) = $asset =~ /\.(css|js|ico)$/)
  {
    if($Everything::CONF->use_local_assets)
    {
      if($asset =~ /react/)
      {
        return "/$asset";
      }elsif($asset =~ /^static\//)
      {
        # Static assets served directly from /static/ path
        return "/$asset";
      }else{
        return "/$ext/$asset";
      }
    }else{
      $asset =~ s/^\/?react\///;

      # Static assets (favicon.ico, etc.) don't use compression prefix
      if($asset =~ /^static\//)
      {
        return $Everything::CONF->assets_location."/$asset";
      }
    }
  }

  my $compression = $this->best_compression_type;

  if($compression)
  {
    return $Everything::CONF->assets_location."/$compression/$asset";
  }else{
    return $Everything::CONF->assets_location."/$asset";
  }
}

sub display_preferences
{
  my ($this, $vars) = @_;

  my $nodelet_sections = {"vit" => [qw(nodeinfo maintenance nodeutil list misc)],"edn" => [qw(edev util)],"rtn" => [qw(cwu edc nws)]};

  my $prefs = {};
  foreach my $nodelet (keys %$nodelet_sections)
  {
    foreach my $var (@{$nodelet_sections->{$nodelet}})
    {
      my $prefname = $nodelet."_hide$var";
      $prefs->{$prefname} = $vars->{$nodelet."_hide$var"} || 0;
    }
  }

  $prefs->{num_newwus} = $vars->{num_newwus} || 20;
  $prefs->{nw_nojunk} = ($vars->{nw_nojunk})?(\1):(\0);
  # The page header leaves out who created an e2node for a viewer who hides it (#4733).
  $prefs->{hideauthore2node} = ($vars->{hideauthore2node})?(\1):(\0);

  return $prefs;
}

# A weblog shows a linked node only to a viewer who may read that node. $user may be a
# blessed user or a user hashref.
sub weblog_entry_readable
{
  my ($this, $user, $node_id) = @_;

  my $node = $this->node_by_id($node_id) or return 0;
  my $viewer = blessed($user) ? $user : $this->node_by_id(ref $user ? $user->{node_id} : $user);
  return 0 unless $viewer;
  return $node->can_read_node($viewer) ? 1 : 0;
}

sub weblogs_structure
{
  my ($this, $weblogid, $user) = @_;

  my $csr = $this->{db}->sqlSelectMany("*", "weblog","weblog_id=".int($weblogid)." and removedby_user=0 order by linkedtime DESC limit 10");
  my $structure = [];

  while(my $row = $csr->fetchrow_hashref)
  {
    my $linker_user = $this->{db}->getNode($row->{linkedby_user});
    my $linker_user_struct = {"node_id" => 0, "title" => "Deleted user", "type" => "deleteduser"};
    if($linker_user)
    {
      $linker_user_struct = {"node_id" => $linker_user->{node_id}, "title" => $linker_user->{title}, "type" => $linker_user->{type}->{title}};
    }

    my $weblogged_node = $this->{db}->getNode($row->{to_node});
    next unless $weblogged_node;
    next unless $this->weblog_entry_readable($user, $row->{to_node});

    push @$structure, {node_id => $row->{to_node}, linkedtime => $row->{linkedtime}, linkedby_user => $linker_user_struct, title => $weblogged_node->{title}, type => $weblogged_node->{type}->{title}};
  }

  return $structure;
}

# What the New Writeups nodelet, page and feeds list for this user
sub filtered_newwriteups
{
  my ($this, $USER, $limit) = @_;

  my $iseditor = $this->isEditor($USER);
  return $this->_newwriteups_for($USER, $limit || 40,
    sub { my ($wu) = @_; return $iseditor || (!$wu->{notnew} && !$wu->{is_junk}) });
}

# What the New Logs nodelet lists: every recent log, including the ones kept out of New Writeups,
# which is where daylogs start (#3350)
sub filtered_newlogs
{
  my ($this, $USER, $limit) = @_;

  my $iseditor = $this->isEditor($USER);
  return $this->_newwriteups_for($USER, $limit || 20,
    sub { my ($wu) = @_; return $wu->{is_log} && ($iseditor || !$wu->{is_junk}) });
}

# The first $limit recent writeups that $wanted accepts, less those by authors the user hides
sub _newwriteups_for
{
  my ($this, $USER, $limit, $wanted) = @_;

  my $isguest = $this->isGuest($USER);

  my %unfavorite_users;
  if(not $isguest)
  {
    my $VARS = Everything::getVars($USER);
    %unfavorite_users = map { $_ => 1 } (($VARS->{unfavoriteusers} // '') =~ /(\d+)/g);
  }

  my $writeupsdata = $this->{db}->stashData("newwriteups");
  return [] unless UNIVERSAL::isa($writeupsdata,"ARRAY");

  my $filteredwriteups = [];
  foreach my $wu (@$writeupsdata)
  {
    last if @$filteredwriteups >= $limit;
    next if $wu->{author} and $unfavorite_users{$wu->{author}{node_id}};
    next unless $wanted->($wu);

    foreach my $key (qw(is_junk notnew is_log))
    {
      $wu->{$key} = $wu->{$key} ? \1 : \0;
    }

    if(not $isguest)
    {
      $wu->{hasvoted} = ($this->hasVoted($wu->{node_id},$USER))?(\1):(\0);
    }

    push(@$filteredwriteups, $wu);
  }

  return $filteredwriteups;
}

sub updateNewWriteups
{
  my ($this) = @_;

  my $datastash = Everything::DataStash::newwriteups->new(APP => $this, CONF => $this->{conf}, DB => $this->{db});
  return $datastash->generate();
}

=head2 buildOtherUsersData

Build the data structure for the Other Users nodelet / chatroom user list.
Returns a hashref with user list, room info, permissions, etc.

Parameters:
  $USER - The user node for whom to build the data

Returns:
  Hashref with structure:
    userCount, currentRoom, currentRoomId, rooms, availableRooms,
    canCloak, isCloaked, suspension, canCreateRoom, createRoomSuspended

=cut

# Builds the Usergroup Writeups nodelet payload: the selected group, its 14
# most-recent (non-removed) weblog writeups, the user's available groups, and
# restricted/editor flags. $override_title (optional) selects a group directly
# (used by the API refresh endpoint, GET /api/usergroups/:id/writeups, so the
# nodelet can repaint in place); otherwise the user's nodeletusergroup pref (or
# the default group) is used. Returns undef when the resolved group does not
# exist, so the caller can leave usergroupData unset (parity with the original
# nodelet builder).
sub buildUsergroupWriteupsData
{
  my ($this, $USER, $VARS, $override_title) = @_;

  my $isEd = $this->isEditor($USER);

  # Get user's available weblog groups first
  my $can_weblog = $VARS->{can_weblog} || '';
  my @groupids = split(',', $can_weblog);

  # If can_weblog is empty, get all usergroups the user is a member of
  unless (@groupids && $groupids[0]) {
    my $membership_csr = $this->{db}->sqlSelectMany(
      'DISTINCT nodegroup_id',
      'nodegroup',
      "node_id=$$USER{node_id}"
    );
    while (my $row = $membership_csr->fetchrow_hashref()) {
      push @groupids, $row->{nodegroup_id};
    }
  }

  # Default to first available group, or fallback if none
  my $default_group_title = 'edev';  # Fallback for dev environment
  if(@groupids && $groupids[0]) {
    my $first_group = $this->{db}->getNodeById($groupids[0], 'light');
    $default_group_title = $first_group->{title} if $first_group;
  }

  my $ug_title = $override_title || $VARS->{nodeletusergroup} || $default_group_title;
  my $ug = $this->{db}->getNode($ug_title, 'usergroup');

  return unless $ug;

  my $view_weblog = $ug->{node_id};
  my $isRestricted = ($view_weblog == 114 || $view_weblog == 923653);

  # Get writeups from this usergroup's weblog
  my @writeups = ();
  my $wclause = "weblog_id='$view_weblog' AND removedby_user=''";
  my $csr = $this->{db}->sqlSelectMany('*','weblog',$wclause,'order by tstamp desc');
  my $counter = 0;
  my $limit = 14;
  while(($counter <= $limit) && (my $ref = $csr->fetchrow_hashref()))
  {
    my $N = $this->{db}->getNodeById($ref->{to_node});
    next unless $N;
    next unless $this->weblog_entry_readable($USER, $N->{node_id});
    push @writeups, {
      node_id => $N->{node_id},
      title => $N->{title}
    };
    $counter++;
  }

  # Build available usergroups for dropdown (reuse groupids from above)
  my @availableGroups = ();
  my %seen = ();  # Track which groups we've already added

  foreach my $gid (@groupids)
  {
    my $g = $this->{db}->getNodeById($gid, 'light');
    if ($g) {
      push @availableGroups, {
        node_id => $g->{node_id},
        title => $g->{title}
      };
      $seen{$g->{node_id}} = 1;
    }
  }

  # Ensure current group is always in the list (even if not in can_weblog)
  unless ($seen{$ug->{node_id}}) {
    unshift @availableGroups, {
      node_id => $ug->{node_id},
      title => $ug->{title}
    };
  }

  return {
    currentGroup => {
      node_id => $ug->{node_id},
      title => $ug->{title}
    },
    writeups => \@writeups,
    availableGroups => \@availableGroups,
    isRestricted => $isRestricted,
    isEditor => $isEd
  };
}

sub buildOtherUsersData
{
  my ($this, $USER) = @_;

  my $current_room_id = $USER->{in_room} || 0;
  my $user_is_editor = $this->isEditor($USER);
  my $user_is_chanop = $this->isChanop($USER);
  my $uservars = $this->getVars($USER);
  my $infravision = $uservars->{infravision} || 0;

  # Random user actions (from original implementation)
  my @doVerbs = ('eating', 'watching', 'stalking', 'filing',
                'noding', 'amazed by', 'tired of', 'crying for',
                'thinking of', 'fighting', 'bouncing towards',
                'fleeing from', 'diving into', 'wishing for',
                'skating towards', 'playing with',
                'upvoting', 'learning of', 'teaching',
                'getting friendly with', 'frowned upon by',
                'sleeping on', 'getting hungry for', 'touching',
                'beating up', 'spying on', 'rubbing', 'caressing',
                '');  # Blank - sometimes omit verb entirely
  my @doNouns = ('a carrot', 'some money', 'EDB', 'nails', 'some feet',
                'a balloon', 'wheels', 'soy', 'a monkey', 'a smurf',
                'an onion', 'smoke', 'the birds', 'you!', 'a flashlight',
                'hash', 'your speaker', 'an idiot', 'an expert', 'an AI',
                'the human genome', 'upvotes', 'downvotes',
                'their pants', 'smelly cheese', 'a pink elephant',
                'teeth', 'a hippopotamus', 'noders', 'a scarf',
                'your ear', 'killer bees', 'an angst sandwich',
                'Butterfinger McFlurry');

  # Get ignore list for current user
  my $user_is_admin = $this->isAdmin($USER);
  my %ignoring = ();
  my $ignore_csr = $this->{db}->sqlSelectMany(
    'ignore_node',
    'messageignore',
    'messageignore_id=' . $USER->{node_id}
  );
  while(my ($ignore_id) = $ignore_csr->fetchrow_array()) {
    $ignoring{$ignore_id} = 1;
  }

  # Get all users - including current user for multi-room support
  my $wherestr = '1=1';  # Include all users

  # Editors/chanops/infravision can see invisible users
  unless($user_is_editor || $user_is_chanop || $infravision) {
    $wherestr .= ' AND r.visible=0';
  }

  my $csr = $this->{db}->sqlSelectMany(
    'r.member_user, r.room_id, r.visible, r.borgd, r.experience',
    'room r',
    $wherestr
  );

  my @noderlist = ();

  while(my $row = $csr->fetchrow_hashref()) {
    my $user = $this->{db}->getNodeById($row->{member_user});
    next unless $user;

    # Skip ignored users (unless admin)
    next if $ignoring{$user->{node_id}} && !$user_is_admin;

    my $other_uservars = $this->getVars($user);

    # Get last node info from user VARS
    my $jointime = $this->convertDateToEpoch($user->{createtime});
    my ($lastnode, $lastnodetime, $lastnodehidden);
    my $lastnodeid = $other_uservars->{lastnoded};

    if($lastnodeid) {
      $lastnode = $this->{db}->getNodeById($lastnodeid);
      if($lastnode) {
        $lastnodetime = $lastnode->{publishtime};
        $lastnodehidden = $lastnode->{notnew};
        # Nuked writeups can mess this up, so check there really is a lastnodetime
        $lastnodetime = $this->convertDateToEpoch($lastnodetime) if $lastnodetime;
      }
    }

    # Haven't been here for a month or haven't noded? Reset to 0
    if(time() - $jointime < 2592000 || !$lastnodetime) {
      $lastnodetime = 0;
    }

    # Active days from votesrefreshed VARS (votes refresh when user logs in)
    my $activeDays = $other_uservars->{votesrefreshed} || 0;

    push @noderlist, {
      user => $user,
      uservars => $other_uservars,
      roomId => $row->{room_id},
      visible => $row->{visible},
      borgd => $row->{borgd},
      experience => $row->{experience},
      lastNodeTime => $lastnodetime,
      lastNodeId => $lastnodeid,
      lastNode => $lastnode,
      lastNodeHidden => $lastnodehidden,
      activeDays => $activeDays
    };
  }

  # Sort by room (current room first), then by last node time, then by active days
  @noderlist = sort {
    ($b->{roomId} == $current_room_id) <=> ($a->{roomId} == $current_room_id)
    || $b->{roomId} <=> $a->{roomId}
    || $b->{lastNodeTime} <=> $a->{lastNodeTime}
    || $b->{activeDays} <=> $a->{activeDays}
  } @noderlist;

  # Build user display list
  my %room_users = ();
  my $userCount = 0;
  my $showActions = $uservars->{showuseractions} ? 1 : 0;

  foreach my $noder (@noderlist) {
    my $user = $noder->{user};
    my $other_uservars = $noder->{uservars};
    my $roomId = $noder->{roomId};

    # Skip current user if they're in a different room (prevents stale room table entries)
    if($user->{node_id} == $USER->{node_id} && $roomId != $current_room_id) {
      next;
    }

    # Check for Halloween costume
    # Costumes are stored as string names in $VARS->{costume}, not node IDs
    my $displayUser = $user;
    my $costume_name = $this->costume_name($user, $other_uservars);
    if($costume_name) {
      # Create a pseudo-user structure with just the costume name as title
      # The actual user link will still point to the real user's node_id
      $displayUser = { title => $costume_name };
    }

    # Check if same user
    my $sameUser = ($user->{node_id} == $USER->{node_id});

    # Calculate account age
    my $jointime = $this->convertDateToEpoch($user->{createtime});
    my $accountage = time() - $jointime;
    my $getTime = int($accountage / (24*60*60));

    # Build flags array (structured data, not HTML)
    my @flags = ();

    # New user indicator (only visible to admins/editors)
    my $newbielook = $user_is_admin || $user_is_editor;
    if($newbielook && $getTime <= 30) {
      push @flags, {
        type => 'newuser',
        days => $getTime,
        veryNew => ($getTime <= 3) ? 1 : 0
      };
    }

    # Staff indicators (only if user is not hiding their own symbols)
    my $hideSymbols = $this->getParameter($user, 'hide_chatterbox_staff_symbol');
    if($this->isAdmin($user) && !$hideSymbols) {
      push @flags, { type => 'god' };
    }
    if($this->isEditor($user, 'nogods') && !$this->isAdmin($user) && !$hideSymbols) {
      push @flags, { type => 'editor' };
    }
    my $thisChanop = $this->isChanop($user, 'nogods');
    if($thisChanop) {
      push @flags, { type => 'chanop' };
    }

    # Borged indicator (for editors/chanops)
    if(($user_is_editor || $user_is_chanop) && $noder->{borgd}) {
      push @flags, { type => 'borged' };
    }

    # Invisibility indicator (for editors/chanops/infravision)
    if(($user_is_editor || $user_is_chanop || $infravision) && $noder->{visible} == 1) {
      push @flags, { type => 'invisible' };
    }

    # Room indicator - show if user is in different room and viewer is Outside
    if($roomId != 0 && $current_room_id == 0) {
      my $rm = $this->{db}->getNodeById($roomId);
      if($rm) {
        push @flags, {
          type => 'room',
          roomId => $roomId,
          roomTitle => $rm->{title}
        };
      }
    }

    # User action or recent noding
    my $action = undef;

    # Add user actions (2% chance, not for same user)
    if($showActions && !$sameUser && (0.02 > rand())) {
      $action = {
        type => 'action',
        verb => $doVerbs[int(rand(@doVerbs))],
        noun => $doNouns[int(rand(@doNouns))]
      };
    }

    # Add recent noding link (2% chance, replaces action if triggered)
    # Check: noded in last week AND writeup not hidden
    if($showActions && (0.02 > rand())) {
      if((time() - $noder->{lastNodeTime}) < 604800 && !$noder->{lastNodeHidden}) {
        if($noder->{lastNode}) {
          my $lastnodeparent = $this->{db}->getNodeById($noder->{lastNode}->{parent_e2node});
          $action = {
            type => 'recent',
            nodeId => $noder->{lastNode}->{node_id},
            nodeTitle => $noder->{lastNode}->{title},
            parentTitle => $lastnodeparent ? $lastnodeparent->{title} : ''
          };
        }
      }
    }

    # Build structured user data
    my $userData = {
      userId => $user->{node_id},
      username => $user->{title},
      displayName => $displayUser->{title},
      isCurrentUser => $sameUser ? 1 : 0,
      flags => \@flags
    };
    $userData->{action} = $action if $action;

    # Add to room's user list
    push @{$room_users{$roomId}}, $userData;
    $userCount++;
  }

  # Build rooms array. Always populate title (#3990) — when the viewer
  # was the only person in their room, the old "only set when >1 room"
  # gate left rooms[0].title as an empty string while currentRoom
  # reported the real name, which is a confusing API contract. Whether
  # to render a header is a presentation choice, so we leave it to the
  # client (OtherUsers.js / MobileChatModal.js gate on rooms.length > 1).
  my @rooms = ();
  foreach my $roomId (sort { ($b == $current_room_id) <=> ($a == $current_room_id) || $b <=> $a } keys %room_users) {
    my $roomTitle;
    if($roomId == 0) {
      $roomTitle = 'Outside';
    } else {
      my $room = $this->{db}->getNodeById($roomId);
      $roomTitle = ($room && $room->{type}{title} eq 'room') ? $room->{title} : 'Unknown Room';
    }

    push @rooms, {
      title => $roomTitle,
      users => $room_users{$roomId}
    };
  }

  # Get current room name
  my $room_node = $this->{db}->getNodeById($current_room_id);
  my $currentRoom = $room_node ? $room_node->{title} : '';

  # Get available rooms for dropdown
  my @available_rooms = ();

  # First, get system rooms from 'e2 rooms' nodegroup
  my $rooms_group = $this->{db}->getNode('e2 rooms', 'nodegroup');
  if ($rooms_group && $rooms_group->{group}) {
    foreach my $room_id (@{$rooms_group->{group}}) {
      my $room = $this->{db}->getNodeById($room_id);
      next unless $room;
      next unless $this->canEnterRoom($room, $USER, $uservars);

      push @available_rooms, {
        room_id => int($room->{node_id}),
        title => $room->{title}
      };
    }
  }

  # Second, get user-created rooms from roomdata table
  my $room_csr = $this->{db}->sqlSelectMany('roomdata_id', 'roomdata', '', 'roomdata_id');
  if ($room_csr) {
    while (my ($room_id) = $room_csr->fetchrow_array()) {
      my $room = $this->{db}->getNodeById($room_id);
      next unless $room;
      next unless $room->{type}{title} eq 'room';
      next unless $this->canEnterRoom($room, $USER, $uservars);

      # Check if already added from nodegroup (avoid duplicates)
      next if grep { $_->{room_id} == $room_id } @available_rooms;

      push @available_rooms, {
        room_id => int($room->{node_id}),
        title => $room->{title}
      };
    }
    $room_csr->finish();
  }

  # Add "outside" option
  push @available_rooms, {
    room_id => 0,
    title => 'outside'
  };

  # Check cloak permissions
  my $can_cloak = $this->userCanCloak($USER) ? 1 : 0;
  my $is_cloaked = $uservars->{visible} ? 1 : 0;

  # Check room change suspension
  my $suspension_info = $this->isSuspended($USER, 'changeroom');
  my $suspension = undef;
  if ($suspension_info) {
    if (defined($suspension_info->{ends}) && $suspension_info->{ends} != 0) {
      my $seconds_remaining = $this->convertDateToEpoch($suspension_info->{ends}) - time();
      $suspension = {
        type => 'temporary',
        seconds_remaining => int($seconds_remaining)
      };
    } else {
      $suspension = {
        type => 'indefinite'
      };
    }
  }

  # Check room creation permissions
  my $is_chanop = $this->isChanop($USER);
  my $user_level = $this->getLevel($USER);
  my $required_level = $Everything::CONF->create_room_level || 0;
  my $can_create_room = ($user_level >= $required_level || $this->isAdmin($USER) || $is_chanop) ? 1 : 0;
  my $create_room_suspended = $this->isSuspended($USER, 'room') ? 1 : 0;

  # Count users in current room only
  my $currentRoomUserCount = 0;
  if (exists $room_users{$current_room_id}) {
    $currentRoomUserCount = scalar(@{$room_users{$current_room_id}});
  }

  return {
    userCount => $userCount,
    currentRoomUserCount => $currentRoomUserCount,
    currentRoom => $currentRoom,
    currentRoomId => int($current_room_id),
    rooms => \@rooms,
    availableRooms => \@available_rooms,
    canCloak => $can_cloak,
    isCloaked => $is_cloaked,
    suspension => $suspension,
    canCreateRoom => $can_create_room,
    createRoomSuspended => $create_room_suspended
  };
}

# Build the small per-node CONTENT keys for the guest fast-path (#4371) -- the part that
# varies by node. Matches exactly what buildNodeInfoStructure produces for a guest on a
# non-React node (node_id/title/nodetype + the node sub-hash); the chrome comes from cache.
sub _build_guest_content {
  my ($this, $e2, $NODE) = @_;
  $e2->{node_id}  = $$NODE{node_id};
  $e2->{title}    = $$NODE{title};
  $e2->{nodetype} = $NODE->{type}->{title};
  $e2->{node} = {
    title        => $NODE->{title},
    type         => $NODE->{type}->{title},
    node_id      => $NODE->{node_id},
    createtime   => $this->convertDateToEpoch($NODE->{createtime}),
    can_bookmark => $this->can_bookmark($NODE) ? \1 : \0,
  };
  return;
}

# Node types that render their content + page-dependent chrome (notificationsData/etc.) via a
# Page class -- these must build fresh and cannot use the cached (node-independent) guest chrome.
my %GUEST_CACHE_REACT_TYPES = map { $_ => 1 }
  qw(superdoc superdocnolinks fullpage restricted_superdoc oppressor_superdoc maintenance nodelet);

sub buildNodeInfoStructure
{
  my ($this, $NODE, $USER, $VARS, $query, $REQUEST, $opts) = @_;
  $opts ||= {};

  # GUEST FAST-PATH (#4371): for a guest viewing a non-React-document node, hydrate the
  # node-independent chrome from the build-keyed guestchrome cache and build only the small
  # per-node content -- skipping the expensive chrome assembly (feeds, etc.). Bypassed when
  # guestchrome is BUILDING the cache (skip_guest_cache -- else infinite recursion), and for
  # React-document types whose content + page-dependent chrome must render fresh.
  if (!$opts->{skip_guest_cache} && $this->isGuest($USER)
      && !$GUEST_CACHE_REACT_TYPES{$NODE->{type}->{title}})
  {
    require Everything::DataStash::guestchrome;
    my $chrome = Everything::DataStash::guestchrome->new(
      APP => $this, CONF => $this->{conf}, DB => $this->{db} )->current_or_build;
    if ($chrome) {
      my $e2 = { %$chrome };
      # Returns the cached chrome + per-node content, untyped: int-key coercion is done
      # client-side now (react/utils/normalizeE2 at ingestion, #4381 interim / undo #4383).
      $this->_build_guest_content($e2, $NODE);
      return $e2;
    }
  }

  # Convert USER hashref to blessed object for use throughout this function
  my $user_node = $this->node_by_id($USER->{node_id});

  my $e2 = {};
  $e2->{node_id} = $$NODE{node_id};
  $e2->{title} = $$NODE{title};
  $e2->{guest} = ($this->isGuest($USER))?(1):(0);

  # The e2node a softlink from this page starts at: the e2node itself, or a writeup's parent.
  # 0 elsewhere, so following a link from any other page makes no softlink.
  my $page_type = $NODE->{type}{title} // '';
  $e2->{softlink_from} = $e2->{guest} ? 0
    : $page_type eq 'e2node'  ? int($$NODE{node_id})
    : $page_type eq 'writeup' ? int($$NODE{parent_e2node} || 0)
    : 0;

  # The e2node whose link or search led here (gotoNode sets softlinkedFrom). The search box
  # starts with its title, so going back to it softlinks the other way too.
  my $came_from = ($e2->{guest} || !$query) ? undef : $query->param('softlinkedFrom');
  if ($came_from && $came_from =~ /\A\d+\z/)
  {
    my $FROM = $this->{db}->getNodeById($came_from);
    $e2->{lastnode_title} = $FROM->{title} if $FROM && $FROM->{type}{title} eq 'e2node';
  }

  # Derive messages nodelet presence from user's nodelet configuration
  # Messages nodelet node_id is 2044453
  $e2->{hasMessagesNodelet} = (($VARS->{nodelets} || '') =~ /2044453/) ? 1 : 0;

  $e2->{noquickvote} = 1 if($VARS->{noquickvote});
  $e2->{nonodeletcollapser} = 1 if($VARS->{nonodeletcollapser});
  $e2->{use_local_assets} = $this->{conf}->use_local_assets;

  if($e2->{use_local_assets} == 0)
  {
    $e2->{assets_location} = $this->{conf}->assets_location;
  }else{
    $e2->{assets_location} = "";
  }

  $e2->{display_prefs} = $this->display_preferences($VARS);

  # User identity object. Assembly moved to Everything::PageState::_build_user (#4367,
  # #4257 Phase 2b). Always present; logged-in users also get gp/xp/level/votes/cools/etc.
  $e2->{user} = Everything::PageState->_build_user($this, $USER, $VARS);

  # Borg lifecycle: `borged` is the unix timestamp of the borging; a borg lasts
  # 300 + 60*(2*numborged) seconds. Expire it here, once, so chat re-enables and
  # the value doesn't linger (this also heals legacy `borged=1` flag values).
  # Mirrors the old personal_session XML ticker, which the React client no longer
  # polls. The active countdown is shown in the Chatterbox nodelet.
  $this->expire_borg_if_due($USER, $VARS);

  # Chatterbox data - room topic and initial messages for current room
  $e2->{chatterbox} ||= {};
  # Borg status drives the chatterbox countdown ("You are borged! MM:SS") and
  # hides the input. Only active borgs reach here (expired ones cleared above).
  $e2->{chatterbox}->{borged}    = $VARS->{borged} ? int($VARS->{borged}) : 0;
  $e2->{chatterbox}->{numborged} = int($VARS->{numborged} || 1);
  # Skip the chatterbox room build for guests (#4419). A guest has no chatterbox
  # nodelet and can't chat, yet the Guest User node has in_room=0 (defined), which
  # used to drag every guest render through Room Topics + a getRecentChatter query
  # + mini-message loads. The catbox-archive bot reads chatter via the universal
  # message ticker, not this chrome key, so guests lose nothing.
  if (!$this->isGuest($USER) && defined $USER->{in_room}) {
    # The member's chat state, for the notices above the chatter (#4868): public chatter
    # turned off with /chatteroff, a chat suspension, and easter eggs (the /egg commands).
    $e2->{chatterbox}->{publicChatterOff} = $VARS->{publicchatteroff} ? \1 : \0;
    $e2->{chatterbox}->{chatSuspended}    = $this->isSuspended($USER, 'chat') ? \1 : \0;
    $e2->{chatterbox}->{easterEggs}       = int($VARS->{easter_eggs} || 0);

    # Get room name
    if ($USER->{in_room} == 0) {
      $e2->{chatterbox}->{roomName} = 'outside';
    } else {
      my $room = $this->{db}->getNodeById($USER->{in_room});
      if ($room && $room->{type}{title} eq 'room') {
        $e2->{chatterbox}->{roomName} = $room->{title};
      } else {
        # Their room no longer exists (old-room cleanup, or deleted): back outside.
        $this->changeRoom($USER, undef, 1);
        $USER->{in_room} = 0;
        $e2->{chatterbox}->{roomName} = 'outside';
      }
    }

    # Get room topic
    my $settingsnode = $this->{db}->getNode('Room Topics', 'setting');
    if ($settingsnode) {
      my $topics = $this->getVars($settingsnode);
      if ($topics && defined $topics->{$USER->{in_room}}) {
        $e2->{chatterbox}->{roomTopic} = $topics->{$USER->{in_room}};
      }
    }

    # Get initial chatter messages for the room (prevents redundant API call on page load)
    # Use configured time window (default 5 minutes)
    my $window_minutes = $this->{conf}->chatter_time_window_minutes;
    my $time_ago = $this->{db}->sqlSelect("DATE_SUB(NOW(), INTERVAL $window_minutes MINUTE)");
    my $initialChatter = $this->getRecentChatter({
      room => $USER->{in_room},
      limit => 30,
      since => $time_ago,
      user => $USER
    });
    $e2->{chatterbox}->{messages} = $initialChatter || [];

    # If Messages nodelet is not in sidebar, show mini-messages in Chatterbox
    # Check if hasMessagesNodelet flag was set by Controller
    if (!$e2->{hasMessagesNodelet}) {
      $e2->{chatterbox}->{showMessagesInChatterbox} = 1;

      # Load last 5 private messages for mini-messages display
      my $mini_messages = $this->get_messages($USER, 5, 0); # limit 5, archive 0 (pass hashref not blessed)
      $e2->{chatterbox}->{miniMessages} = $mini_messages || [];
    } else {
      $e2->{chatterbox}->{showMessagesInChatterbox} = 0;
    }
  }

  $e2->{node} ||= {};
  $e2->{node}->{title} = $NODE->{title};
  $e2->{node}->{type} = $NODE->{type}->{title};
  $e2->{node}->{node_id} = $NODE->{node_id};
  $e2->{node}->{createtime} = $this->convertDateToEpoch($NODE->{createtime});
  # Server-authoritative: lets the React PageActions hide the bookmark button on
  # nodes that set disable_bookmark (front page / superdocs / writeups), rather than
  # showing it and failing on click. JSON boolean so {flag && ...} is safe.
  $e2->{node}->{can_bookmark} = $this->can_bookmark($NODE) ? \1 : \0;

  $e2->{lastCommit} = $this->{conf}->last_commit;
  $e2->{architecture} = $this->{conf}->architecture;

  $e2->{nodetype} = $NODE->{type}->{title};
  $e2->{developerNodelet} = {};

  # New Writeups is always loaded - it's core to site navigation (mobile bottom nav)
  $e2->{newWriteups} = $this->filtered_newwriteups($USER);

  my $nodelets = $VARS->{nodelets};
  $nodelets = "" unless defined($nodelets);

  # Cover for display on nodelet pages
  $nodelets .= ",$NODE->{node_id}";

  # New Logs nodelet (second half) - daylogLinks. Datastash passthrough via the shared
  # Everything::PageState::_build_stash builder (#4257 Phase 2b). Gate stays here.
  if($nodelets =~ /1923735/)
  {
    $e2->{daylogLinks} = Everything::PageState->_build_stash($this->{db}, "dayloglinks");
    $e2->{newLogs} = $this->filtered_newlogs($USER);
  }

  # Recommended Reading or ReadThis
  if($this->isGuest($USER) or $nodelets =~ /2027508/ or $nodelets =~ /1157024/)
  {
    foreach my $section (qw/coolnodes staffpicks/)
    {
      my $section_data = $this->{db}->cached_stash($section);
      $section_data = [] unless(defined($section_data) and UNIVERSAL::isa($section_data,"ARRAY"));

      my $final_section_data = [];

      for my $i (0..scalar(@$section_data)-1)
      {
        if($section_data->[$i] =~ /^\d+$/)
        {
          my $n = $this->{db}->getNodeById($section_data->[$i]);
          if($n)
          {
            push @$final_section_data, {"node_id" => $n->{node_id}, "title" => $n->{title}, "type" => $n->{type}{title}};
          }
        }else{
          push @$final_section_data, $section_data->[$i];
        }
      }
      $e2->{$section} = $final_section_data;
    }
  }

  # ReadThis news section - the front-page "News" list. Assembly moved to
  # Everything::PageState::_build_news (#4257 Phase 2b). The nodelet gate stays
  # here, so $e2->{news} is omitted unless the ReadThis nodelet (1157024) is installed.
  if($nodelets =~ /1157024/)
  {
    $e2->{news} = Everything::PageState->_build_news($this->{db});
  }

  # Epicenter data - always sent for logged-in users (regardless of nodelet)
  # The Epicenter nodelet ID is 262
  # Note: user fields (gp, experience, level, gpOptOut, node_id, title, guest, votesleft, coolsleft)
  # are available globally on e2.user - no need to duplicate here
  #
  # A brand-new user has no configured nodelets yet; Node::user::nodelets() then
  # falls back to default_nodelets (which lead with Epicenter) and renders it.
  # Check the same effective list here, otherwise showEpicenterZen flashes the
  # no-Epicenter bar before the real Epicenter appears.
  my $effective_nodelets = (defined($VARS->{nodelets}) && $VARS->{nodelets} ne '')
    ? $VARS->{nodelets}
    : ($this->isGuest($USER) ? '' : join(",", @{$this->{conf}->default_nodelets}));
  my $has_epicenter_nodelet = ($effective_nodelets =~ /262/);

  # Epicenter nodelet - per-user identity/progression header. Assembly moved to
  # Everything::PageState::_build_epicenter (#4367, #4257 Phase 2b). NOTE: that builder also
  # advances $VARS->{oldexp}/$VARS->{oldGP} (the XP/GP "since last page" side effect), exactly
  # as before. Cross-deps ($has_epicenter_nodelet, the user level) are passed in. Gate stays here.
  if (not $this->isGuest($USER))
  {
    $e2->{epicenter} = Everything::PageState->_build_epicenter(
      $this, $USER, $VARS, $has_epicenter_nodelet, $e2->{user}->{level});
  }

  # Master Control - load for editors/admins (htmlcode will add nodelet to list)
  # Note: isEditor and isAdmin already set globally on e2.user.editor and e2.user.admin
  # Master Control nodelet - editor/admin tooling. Assembly moved to
  # Everything::PageState::_build_masterControl (#4367, #4257 Phase 2b). The currentUserId key
  # (set for editors) stays here -- it's a separate key. Gate stays here.
  if($this->isEditor($USER) || $this->isAdmin($USER))
  {
    $e2->{masterControl} = Everything::PageState->_build_masterControl($this, $NODE, $VARS, $query, $USER);
    $e2->{currentUserId} = $USER->{node_id} if $this->isEditor($USER);
  }

  # Random Nodes - datastash passthrough via the shared _build_stash builder (#4257 2b)
  if($nodelets =~ /457857/)
  {
    $e2->{randomNodes} = Everything::PageState->_build_stash($this->{db}, "randomnodes");
  }

  # Neglected Drafts - datastash passthrough via the shared _build_stash builder (#4257 2b).
  # Drafts up for review are an editor queue (as with For Review below).
  if($nodelets =~ /2051342/ && $this->isEditor($USER))
  {
    $e2->{neglectedDrafts} = Everything::PageState->_build_stash($this->{db}, "neglecteddrafts");
  }

  # Quick Reference nodelet search term. Assembly moved to
  # Everything::PageState::_build_quickRefSearchTerm (#4367, #4257 Phase 2b). Gate stays here.
  if($nodelets =~ /2146276/)
  {
    $e2->{quickRefSearchTerm} = Everything::PageState->_build_quickRefSearchTerm($this, $NODE, $query);
  }

  # Statistics
  # Statistics nodelet - the viewing user's own progression stats. Assembly moved to
  # Everything::PageState::_build_statistics (#4257 Phase 2b). PER-USER data; the gate
  # (Statistics nodelet 838296 + non-guest) stays here, so $e2->{statistics} is omitted
  # for guests and for users without the nodelet.
  if($nodelets =~ /838296/ and not $this->isGuest($USER))
  {
    $e2->{statistics} = Everything::PageState->_build_statistics($this, $USER, $VARS);
  }

  # Notelet
  if($nodelets =~ /1290534/ and not $this->isGuest($USER))
  {
    my $isLocked = (exists $VARS->{lockCustomHTML}) || (exists $VARS->{noteletLocked});
    my $hasContent = (exists $VARS->{'noteletRaw'}) && length($VARS->{'noteletRaw'});
    my $content = '';

    if ($hasContent) {
      # Call screenNotelet if needed
      unless(exists $VARS->{'noteletScreened'}) {
        $this->screen_notelet($USER, $VARS);
      }
      $content = $VARS->{'noteletScreened'} || '';

      # Strip <script> tags from existing content (legacy cleanup)
      $content =~ s/<script[^>]*>.*?<\/script>//gis;
      $content =~ s/<script[^>]*>//gis;
      $content =~ s/<\/script>//gis;
    }

    $e2->{noteletData} = {
      isLocked => $isLocked ? 1 : 0,
      hasContent => $hasContent ? 1 : 0,
      content => $content,
      isGuest => $this->isGuest($USER) ? 1 : 0
    };
  }

  # Categories nodelet - load categories the current node is in
  if($nodelets =~ /1935779/)
  {
    $e2->{currentNodeId} = $NODE->{node_id};

    # Get categories containing this node (for all users, including guest)
    my $category_linktype = $this->{db}->getNode('category', 'linktype');
    my $linktype_id = $category_linktype->{node_id};
    my $guest_user_id = $this->{conf}->guest_user;
    my $uid = $this->isGuest($USER) ? 0 : $USER->{node_id};
    my $is_editor = $this->isEditor($USER) ? 1 : 0;

    # Get usergroups the user is in (for permission checking)
    my @user_group_ids = ($uid);
    unless ($this->isGuest($USER)) {
      my $sql = "SELECT DISTINCT ug.node_id
        FROM node ug, nodegroup ng
        WHERE ng.nodegroup_id=ug.node_id AND ng.node_id=$uid";
      my $ds = $this->{db}->{dbh}->prepare($sql);
      $ds->execute();
      while (my $n = $ds->fetchrow_hashref) {
        push @user_group_ids, $n->{node_id};
      }
    }

    # Get all categories containing this node
    my $sql = "SELECT c.node_id, c.title, c.author_user, u.title AS author_username
      FROM links l
      JOIN node c ON l.from_node = c.node_id
      LEFT JOIN node u ON c.author_user = u.node_id
      WHERE l.to_node = $NODE->{node_id} AND l.linktype = $linktype_id
      ORDER BY c.title";
    my $ds = $this->{db}->{dbh}->prepare($sql);
    $ds->execute();

    my @current_categories = ();
    while (my $row = $ds->fetchrow_hashref) {
      my $is_public = $row->{author_user} == $guest_user_id;

      # Determine if user can remove from this category
      my $can_remove = 0;
      unless ($this->isGuest($USER)) {
        if ($is_editor) {
          $can_remove = 1;
        }
        elsif (!$is_public) {
          # Check if user owns or is in the owning usergroup
          foreach my $gid (@user_group_ids) {
            if ($gid == $row->{author_user}) {
              $can_remove = 1;
              last;
            }
          }
        }
      }

      push @current_categories, {
        node_id => $row->{node_id},
        title => $row->{title},
        author_user => $row->{author_user},
        author_username => $row->{author_username},
        is_public => $is_public ? 1 : 0,
        can_remove => $can_remove
      };
    }

    $e2->{nodeCategories} = \@current_categories;
  }

  # Most Wanted nodelet - top open bounties. Assembly moved to
  # Everything::PageState::_build_bounties (#4367, #4257 Phase 2b). Gate stays here.
  if($nodelets =~ /1986723/)
  {
    $e2->{bounties} = Everything::PageState->_build_bounties($this);
  }

  # Recent Nodes nodelet - the breadcrumb trail. Assembly moved to
  # Everything::PageState::_build_recentNodes (#4257 Phase 2b). NOTE: that builder also
  # rewrites $VARS->{nodetrail} in place (the page side-effect), exactly as before.
  if($nodelets =~ /1322699/)
  {
    $e2->{recentNodes} = Everything::PageState->_build_recentNodes($this, $NODE, $VARS, $USER);
  }

  # Favorite Noders nodelet - latest writeups by favorited authors. Assembly moved to
  # Everything::PageState::_build_favoriteWriteups (#4257 Phase 2b). Gate (1876005 +
  # non-guest) stays here.
  if($nodelets =~ /1876005/ and not $this->isGuest($USER))
  {
    my $fav = Everything::PageState->_build_favoriteWriteups($this->{db}, $USER);
    $e2->{favoriteWriteups} = $fav if defined $fav;
  }

  # Personal Links nodelet - the user's saved node-title list. List assembly moved to
  # Everything::PageState::_build_personalLinks (#4257 Phase 2b). currentNodeTitle/
  # currentNodeId are still set here -- they ride along with this nodelet's gate.
  if($nodelets =~ /174581/ and not $this->isGuest($USER))
  {
    $e2->{personalLinks} = Everything::PageState->_build_personalLinks($VARS);

    # Just pass the current node title - React will calculate if it can be added
    my $current_title = $NODE->{title};
    $current_title =~ s/(\S{16})/$1 /g;
    $e2->{currentNodeTitle} = $current_title;
    $e2->{currentNodeId} = $NODE->{node_id};
  }

  # Current User Poll nodelet. Assembly moved to Everything::PageState::_build_currentPoll
  # (#4257 Phase 2b). The builder returns undef when there's no active poll, so the key
  # stays absent (matching the original). Gate (1689202) stays here.
  if($nodelets =~ /1689202/)
  {
    my $poll = Everything::PageState->_build_currentPoll($this->{db}, $USER);
    $e2->{currentPoll} = $poll if defined $poll;
  }

  # Usergroup Writeups
  if($nodelets =~ /1924754/)
  {
    my $ugdata = $this->buildUsergroupWriteupsData($USER, $VARS);
    $e2->{usergroupData} = $ugdata if $ugdata;
  }

  # Other Users - Real-time user tracking
  if($nodelets =~ /91/)
  {
    # Use helper method to build the complete data structure
    $e2->{otherUsersData} = $this->buildOtherUsersData($USER);
  }

  # Messages - Private message inbox
  if($nodelets =~ /2044453/)
  {
    # Load initial messages (limit 10 for performance)
    $e2->{messagesData} = $this->get_messages($USER, 10, 0);
  }

  # Notifications - User notification system
  if($nodelets =~ /1930708/)
  {
    $e2->{notificationsData} = $this->buildNotificationsData($NODE, $USER, $VARS, $query);
  }

  # ForReview - Editor draft review queue. nodelet node_id 2068913
  # (see nodepack/nodelet/for_review.xml). The hardcoded id used to be
  # 1930900 which never matched any real nodelet, so forReviewData was
  # silently undefined and the nodelet always rendered empty.
  if($nodelets =~ /2068913/)
  {
    $e2->{forReviewData} = $this->buildForReviewData($USER);
  }

  # Phase 4a: React-rendered documents
  # Check if this node type has a Page class that provides React data
  # Supported types: superdoc, superdocnolinks, fullpage, restricted_superdoc, oppressor_superdoc, maintenance, nodelet
  # Note: writeup and e2node are handled directly by their controllers (Everything::Controller::writeup, e2node)
  my $nodetype = $NODE->{type}->{title};
  my @react_enabled_types = qw(superdoc superdocnolinks fullpage restricted_superdoc oppressor_superdoc maintenance nodelet);
  if ((grep { $nodetype eq $_ } @react_enabled_types) && $user_node) {
    # Derive page name from node title
    my $page_name = $NODE->{title};
    $page_name = lc($page_name);  # Lowercase first
    $page_name =~ s/[\s\/\:\?\'\-\!\.]/_/g;  # Convert special chars to underscores (matches Controller.pm)
    $page_name =~ s/_+/_/g;           # Collapse multiple underscores to single
    $page_name =~ s/_$//g;            # Remove trailing underscore

    my $page_class = "Everything::Page::$page_name";
    my $page_file = "Everything/Page/$page_name.pm";

    # Try to load the Page class if not already loaded
    # Use require which caches results in %INC
    my $page_loaded = 1;
    if (!exists $INC{$page_file}) {
      # Attempt to load - return value indicates success
      $page_loaded = eval { require $page_file; 1; } || 0;
    }

    # Check if Page class exists and has buildReactData method
    if ($page_loaded && $page_class->can('new') && $page_class->can('buildReactData')) {
      # Use real REQUEST object if available (passed from Controller),
      # otherwise create minimal REQUEST object for buildReactData
      my $request_obj = $REQUEST;
      if (!$request_obj) {
        # Create minimal REQUEST with user and node
        my $node_obj = $this->node_by_id($NODE->{node_id});
        $request_obj = Everything::Request->new(user => $user_node, node => $node_obj);
      }

      # Reuse existing page_class_instance from REQUEST if available
      # This is critical for form-processing pages like Sign Up that cache state
      # between display() and buildReactData() calls
      my $page_instance = ($request_obj && $request_obj->can('page_class_instance') && $request_obj->page_class_instance)
        ? $request_obj->page_class_instance
        : $page_class->new();

      # A page that turns this user away (e.g. Security::NoGuest for a guest) never builds its
      # data, whichever path asked for it -- the controllers check first, but the pagestate
      # fallback comes straight here (#4895).
      my $allowed = 1;
      if ($page_instance->can('check_permission') && Scalar::Util::blessed($request_obj->user)) {
        my $result = eval { $page_instance->check_permission($request_obj, $request_obj->node) };
        $allowed = 0 if $result && !$result->allowed;
      }
      my $page_data = $allowed ? $page_instance->buildReactData($request_obj) : {};

      # Automatically enable React page mode for all pages with buildReactData()
      # Both superdoc and fullpage types use PageLayout for content rendering
      $e2->{reactPageMode} = \1;

      # Wrap page data in contentData structure and add type automatically
      # The type is derived from the page name (e.g., "wheel_of_surprise")
      $e2->{contentData} = {
        type => $page_name,
        %{$page_data || {}}  # Spread page data into contentData
      };

      # Build nodelet data for pages with pagenodelets array (fullpage and superdoc)
      # This handles pages like chatterlight (fullpage) and chatterlighter (superdoc)
      if ($page_data->{pagenodelets}) {
        my @pagenodelets = @{$page_data->{pagenodelets}};

        # //= below: the sidebar-nodelet gates above (on $VARS->{nodelets}) may have
        # already built these for the same user. When a page also declares the nodelet in
        # its pagenodelets, only build if not already present -- defined-or short-circuits
        # the (identical) builder call instead of rebuilding and overwriting. #3981 dedup.

        # Check for Notifications nodelet (1930708)
        if (grep { $_ == 1930708 } @pagenodelets) {
          $e2->{notificationsData} //= $this->buildNotificationsData($NODE, $USER, $VARS, $query);
        }

        # Check for Other Users nodelet (1969174)
        if (grep { $_ == 1969174 } @pagenodelets) {
          $e2->{otherUsersData} //= $this->buildOtherUsersData($USER);
        }

        # Check for Messages nodelet (2044453)
        if (grep { $_ == 2044453 } @pagenodelets) {
          $e2->{messagesData} //= $this->get_messages($USER, 10, 0);
        }

        # Note: newWriteups is loaded unconditionally earlier for all users
        # since it's core to site navigation (mobile bottom nav)
      }
    } elsif (my $gate_content = Everything::PureGates::registry()->{$page_name}) {
      # Fall-through pure gate (#4513): no dedicated Everything::Page::$page_name module -- the page
      # is just a static React payload from the whitelist. type defaults to the page name; the
      # registry payload overrides it when it differs (e.g. reputation_graph_horizontal reuses the
      # reputation_graph component with a layout flag).
      $e2->{reactPageMode} = \1;
      $e2->{contentData} = { type => $page_name, %$gate_content };
    } elsif ($nodetype eq 'maintenance' || $nodetype eq 'nodelet') {
      # Maintenance and nodelet nodes use generic system_node display
      # They don't have individual Page classes - all nodes of these types
      # share the same SystemNode React component
      $e2->{reactPageMode} = \1;
      $e2->{contentData} = {
        type => 'system_node',
        nodeType => $nodetype,
        nodeTitle => $NODE->{title},
        nodeId => $NODE->{node_id},
        sourceMap => $this->buildSourceMap($NODE, undef)
      };
    }
  }

  # NOTE: VARS persistence happens in Controller.pm layout() method
  # (for React flow) or HTML.pm (for legacy flow) at END of request
  # NOT here in buildNodeInfoStructure - we want VARS changes to persist
  # across all page loads in the request, then save at the end

  # Pageheader data - for React to render the page header section
  # This includes: createdby, parent link (writeups), firmlinks, "is also a"
  $e2->{pageheader} = $this->buildPageheaderData($NODE, $USER, $user_node);

  # Global reCAPTCHA config for the guest signup modal (AuthModal). Assembly moved to
  # Everything::PageState::_build_recaptcha (#4367, #4257 Phase 2b). Gate stays here.
  if ($this->isGuest($USER)) {
    $e2->{recaptcha} = Everything::PageState->_build_recaptcha($this);
  }

  # Int-key coercion (node_id etc. -> real integers for React keys/truthy guards, #4152/#4108)
  # moved client-side: react/utils/normalizeE2 coerces window.e2 once at ingestion. Page state
  # is API-served + client-rendered, so the client is the right owner; the server hands the blob
  # off untyped. This is the #4381 interim -- undo when source/model coercion lands (#4383).

  return $e2;
}

sub buildPageheaderData
{
  my ($this, $NODE, $USER, $user_node) = @_;

  my $data = {};
  my $ntypet = $NODE->{type}->{title};

  # Createdby - only for e2nodes and logged-in users
  if ($ntypet eq 'e2node' && !$this->isGuest($USER)) {
    my $crby_id = $NODE->{createdby_user} || $NODE->{author_user};
    if ($crby_id) {
      my $crby = $this->{db}->getNodeById($crby_id);
      if ($crby) {
        $data->{createdby} = {
          node_id => $crby->{node_id},
          title => $crby->{title},
          createtime => $NODE->{createtime} || ''
        };
      }
    }
  }

  # Parent link - for writeups, "See all of [parent]"
  if ($ntypet eq 'writeup') {
    my $parent_id = $NODE->{parent_e2node};
    if ($parent_id) {
      my $parent = $this->{db}->getNodeById($parent_id);
      if ($parent && $parent->{node_id}) {
        # Get writeup count from parent's group
        my $group = $parent->{group} || [];
        my $writeup_count = ref($group) eq 'ARRAY' ? scalar(@$group) : 0;
        my $other_count = $writeup_count - 1;

        $data->{parentLink} = {
          node_id => $parent->{node_id},
          title => $parent->{title},
          otherWriteupCount => $other_count
        };
      }
    }
  }

  # Firmlinks - "See also:" section for e2nodes and writeups
  my $target_node;
  if ($ntypet eq 'writeup') {
    my $parent_id = $NODE->{parent_e2node};
    if ($parent_id) {
      my $parent = $this->{db}->getNodeById($parent_id);
      $target_node = $parent if ($parent && $parent->{node_id});
    }
  } elsif ($ntypet eq 'e2node') {
    $target_node = $NODE;
  }

  if ($target_node) {
    # Get firmlinks using linktype
    my $firmlink_type = $this->{db}->getNode('firmlink', 'linktype');
    if ($firmlink_type) {
      my $firmlink_id = $firmlink_type->{node_id};
      my $csr = $this->{db}->sqlSelectMany(
        'to_node, food',
        'links',
        "from_node=$target_node->{node_id} AND linktype=$firmlink_id"
      );

      my @firmlinks = ();
      while (my $row = $csr->fetchrow_hashref()) {
        my $linked_node = $this->{db}->getNodeById($row->{to_node});
        if ($linked_node && $linked_node->{node_id}) {
          push @firmlinks, {
            node_id => $linked_node->{node_id},
            title => $linked_node->{title},
            note => $row->{food} || ''
          };
        }
      }

      $data->{firmlinks} = \@firmlinks if @firmlinks;
    }
  }

  # "Is also a" - for e2nodes when title matches other node types
  if ($ntypet eq 'e2node') {
    my $checked_title = $NODE->{title};

    # Find all nodes with this exact title
    my @matching_nodes = $this->{db}->getNodeWhere({ 'title' => $checked_title });

    if (@matching_nodes > 1) {
      my @other_types = ();

      foreach my $match (@matching_nodes) {
        # Skip the current node
        next if $match->{node_id} == $NODE->{node_id};

        # Get type title, skip if not available
        my $type_title = $match->{type}{title} // '';
        next unless $type_title;

        # Skip drafts
        next if $type_title eq 'draft';

        # Check if user can read this node
        next unless $this->{db}->canReadNode($USER, $match);

        my $entry = {
          node_id => $match->{node_id},
          type => $type_title
        };

        # Special handling for users with message forwarding
        if ($type_title eq 'user') {
          my $full_user = $this->{db}->getNodeById($match->{node_id});
          if ($full_user && $full_user->{message_forward_to}) {
            my $forward_to = $this->{db}->getNodeById($full_user->{message_forward_to});
            if ($forward_to) {
              $entry->{forwardTo} = {
                node_id => $forward_to->{node_id},
                title => $forward_to->{title}
              };
            }
          }
        }

        push @other_types, $entry;
      }

      $data->{isAlso} = \@other_types if @other_types;
    }
  }

  return $data;
}

sub buildSourceMap
{
  my ($this, $NODE, $page) = @_;

  my $sourceMap = {
    githubRepo => 'https://github.com/everything2/everything2',
    branch => 'master',
    commitHash => $this->{conf}->last_commit || 'master',
    components => []
  };

  my $nodetype = $NODE->{type}->{title};
  my $nodetitle = $NODE->{title};

  # Detect nodelets
  if ($nodetype eq 'nodelet') {
    my $component_name = $this->titleToComponentName($nodetitle);

    push @{$sourceMap->{components}}, {
      type => 'react_component',
      name => $component_name,
      path => "react/components/Nodelets/$component_name.js",
      description => 'React component'
    };

    push @{$sourceMap->{components}}, {
      type => 'test',
      name => "$component_name.test.js",
      path => "react/components/Nodelets/$component_name.test.js",
      description => 'Component tests'
    };
  }
  # Detect React documents (superdocs with buildReactData)
  elsif ($nodetype =~ /^(superdoc|superdocnolinks|restricted_superdoc|oppressor_superdoc|fullpage)$/) {
    my $page_name = $this->titleToPageFile($nodetitle);
    my $is_react_page = 0;

    # Check if page class exists and has buildReactData
    if ($page_name) {
      my $page_class = "Everything::Page::$page_name";
      my $page_file = "Everything/Page/$page_name.pm";

      # Check if already loaded or can be loaded
      if (exists $INC{$page_file} || eval { require $page_file; 1; }) {
        $is_react_page = $page_class->can('buildReactData');
      }

      if ($is_react_page) {
        # React page - show Page class and React component
        push @{$sourceMap->{components}}, {
          type => 'page_class',
          name => $page_name,
          path => "ecore/Everything/Page/$page_name.pm",
          description => 'Page class (buildReactData)'
        };

        # Check for React document component
        my $doc_component = $this->titleToComponentName($nodetitle);
        push @{$sourceMap->{components}}, {
          type => 'react_document',
          name => $doc_component,
          path => "react/components/Documents/$doc_component.js",
          description => 'React document component'
        };
      }
    }

    # Legacy page - show document.pm delegation and htmlpage
    if (!$is_react_page) {
      # Find the subroutine name in document.pm
      my $sub_name = $nodetitle;
      $sub_name =~ s/\s+/_/g;
      $sub_name =~ s/[^\w]//g;
      $sub_name = lc($sub_name);

      push @{$sourceMap->{components}}, {
        type => 'delegation',
        name => 'document.pm',
        path => 'ecore/Everything/Delegation/document.pm',
        description => "Document delegation (sub $sub_name)"
      };
      # (htmlpage source-map delegation removed -- htmlpages retired, #4361)
    }
  }
  # Handle maintenance, nodelet and other system node types
  elsif ($nodetype eq 'maintenance' || $nodetype eq 'nodelet' || $nodetype eq 'htmlcode') {
    # Show controller for this node type
    my $controller_class = "Everything::Controller::$nodetype";
    push @{$sourceMap->{components}}, {
      type => 'controller',
      name => $controller_class,
      path => "ecore/Everything/Controller/$nodetype.pm",
      description => 'Controller class'
    };

    # Show React component for system nodes
    push @{$sourceMap->{components}}, {
      type => 'react_component',
      name => 'SystemNode',
      path => 'react/components/Documents/SystemNode.js',
      description => 'Generic system node display component'
    };

    # Show node type table(s) if it has one (sqltable can be comma-separated)
    if ($NODE->{type}->{sqltable}) {
      my @tables = split(/,/, $NODE->{type}->{sqltable});
      for my $table_name (@tables) {
        push @{$sourceMap->{components}}, {
          type => 'database_table',
          name => $table_name,
          path => "nodepack/dbtable/$table_name.xml",
          description => 'Node type table: ' . $table_name
        };
      }
    }
  }

  return $sourceMap;
}

sub titleToComponentName
{
  my ($this, $title) = @_;

  # Convert title to PascalCase component name
  # Examples:
  #   "chatterbox" -> "Chatterbox"
  #   "other users" -> "OtherUsers"
  #   "wheel of surprise" -> "WheelOfSurprise"

  $title =~ s/[^\w\s]//g;  # Remove non-word chars except spaces
  my @words = split(/\s+/, $title);
  my $component_name = join('', map { ucfirst(lc($_)) } @words);

  return $component_name;
}

sub titleToPageFile
{
  my ($this, $title) = @_;

  # Convert title to snake_case page file name (matches Controller.pm title_to_page logic)
  # Examples:
  #   "Wheel of Surprise" -> "wheel_of_surprise"
  #   "Silver Trinkets" -> "silver_trinkets"
  #   "Database Lag-o-meter" -> "database_lag_o_meter"
  #   "Do You C! What I C?" -> "do_you_c_what_i_c"

  my $filename = lc($title);
  $filename =~ s/[\s\/\:\?\'\-\!]/_/g;  # Convert special chars to underscores
  $filename =~ s/_+/_/g;              # Collapse multiple underscores to single
  $filename =~ s/_$//g;               # Remove trailing underscore

  return $filename;
}

sub author_link
{
  my ($this, $authornode) = @_;

  return $this->linkNode($authornode, undef, {-class => 'author'});
}

sub title_link
{
  my ($this, $node) = @_;

  return $this->linkNode($node, undef, {-class => 'title'});
}

sub parenttitle_link
{
  my ($this, $node, $author) = @_;

    # Not getting a real node here, likely a hash of values
    my $parent = $this->{db}->getNodeById($node->{parent_e2node},'light'); 

    if(not defined($parent))
    {
      return qq|<span class="title noparent">(No parent node) |.$this->title_link($node).qq|</span>|;
    }

    return $this->linkNode($parent, undef, {-class => 'title', '#' => $author->{title}, author_id => $author->{node_id}});
}

sub writeuptype_link
{
  my ($this, $node) = @_;

  my $writeuptype = $this->{db}->getNodeById($node->{wrtype_writeuptype});
  my $writeuptypetitle = "broken type";

  if(defined($writeuptype))
  {
    $writeuptypetitle = $writeuptype->{title};
  }

  my $writeuplink = $this->linkNode($node, $writeuptypetitle);

  return qq|<span class="type">($writeuplink)</span>|;
}

sub cool_archive_row
{
  my ($this, $row, $oddrow) = @_;

  my $rowclass = "contentinfo";
  $rowclass .= " oddrow" if $oddrow;

  my $rownode = $this->{db}->getNodeById($row->{node_id});

  my $authornode = $this->{db}->getNodeById($row->{author_user});
  my $authorlink = $this->author_link($authornode);


  my $cooledby = $this->linkNode($row->{cooledby_user});
  my $parenttitle = $this->parenttitle_link($row, $authornode);
  my $wutypelink = $this->writeuptype_link($rownode);

  return qq|<tr class="$rowclass"><td>$parenttitle $wutypelink</td><td>$authorlink</td><td>$cooledby</td></tr>|;

}

# localTimeUse
sub timestamp_preferences
{
  my ($this, $vars, $other_prefs) = @_;
  
  my $translate = {
    "localTimeUse" => "use_local_time",
    "localTimeOffset" => "local_time_offset",
    "localTimeDST" => "local_time_dst",
    "localTime12hr" => "local_time_12hr"};
  
  my $flags = {};
  foreach my $pref (@$other_prefs)
  {
    $flags->{$pref} = 1;
  }

  foreach my $key (%$translate)
  {
    $flags->{$translate->{$key}} = $vars->{$key} if defined($vars->{$key});
  }

  return $flags;
}


#	 hide_time / 1 / hide time (only show the date)
#	 hide_date / 2 / hide date (only show the time)
#	 hide_day_of_week / 4 / hide day of week (only useful if showing date)
#	 show_utc / 8 / show 'UTC' (recommended to show only if also showing time)
#	 show_full_dayname / 16 / show full name of day of week (only useful if showing date)
#	 show_full_month / 32 / show full name of month (only useful if showing date)
#  ignore_local / 64 / ignores user's local time
#	 compact / 128 / compact (yyyy-mm-dd@hh:mm)
#	 hide_seconds / 256 / hide seconds
#	 leading_zeroes / 512 / zero on single-digit hours
#  use_local_time ($VARS->{localTimeUse})
#  local_time_offset ($VARS->{localTimeOffset})
#  local_time_dst ($VARS->{localTimeDST})
#  local_time_12hr ($VARS->{localTime12hr})

sub parse_timestamp
{
  my ($this, $timestamp, $flags) = @_;

  my ($date, $time, $yy, $mm, $dd, $hrs, $min, $sec) = (undef,undef,undef,undef,undef,undef,undef,undef);
 
  if($timestamp =~ /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})$/)
  {
    ($yy, $mm, $dd, $hrs, $min, $sec) = ($1, $2, $3, $4, $5, $6);
    #let's hear it for fudge:
    $mm-=1;
  }elsif($timestamp =~ / /)
  {
    ($date, $time) = split / /,$timestamp;

    ($hrs, $min, $sec) = split /:/, $time;
    ($yy, $mm, $dd) = split /-/, $date;
    $mm-=1;
  }

  # I repeat: let's hear it for fudge!
  return "<em>never</em>" unless (defined $yy && $yy =~ /^\d+$/ && int($yy)>0 && defined $mm && $mm =~ /^-?\d+$/ && int($mm)>-1 && defined $dd && $dd =~ /^\d+$/ && int($dd)>0);

  my $epoch_secs = timelocal( $sec, $min, $hrs, $dd, $mm, $yy);

  if(!($flags->{ignore_local}) && $flags->{use_local_time}) {
    $epoch_secs += $flags->{local_time_offset} if exists $flags->{local_time_offset};
    #add 1 hour = 60 min * 60 s/min = 3600 seconds if daylight savings
    $epoch_secs += 3600 if $flags->{local_time_dst};	#maybe later, only add time if also in the time period for that - but is it true that some places have different daylight savings time stuff?
  }

  my $wday = undef;
  ($sec, $min, $hrs, $dd, $mm, $yy, $wday, undef, undef) = localtime($epoch_secs);
  $yy += 1900;	#stupid Perl
  ++$mm;

  my $niceDate='';
  if(!($flags->{hide_date})) {	#show date
    if ($flags->{compact}) { # compact
      $mm = substr('0'.$mm,-2);
      $dd = substr('0'.$dd,-2);
      $niceDate .= $yy. '-' .$mm. '-' .$dd;
    } else {
      if(!($flags->{hide_day_of_week}))
      {	
        #4=hide week day, 0=show week day
        $niceDate .= ($flags->{show_day_of_week})	#16=full day name, 0=short name
          ? (qw(Sunday Monday Tuesday Wednesday Thursday Friday Saturday))[$wday].', '
          : (qw(Sun Mon Tue Wed Thu Fri Sat))[$wday].' ';
      }

      my $fullMonthName = $flags->{show_full_month};
      $niceDate .= ($fullMonthName
        ? (qw(January February March April May June July August September October November December))
        : (qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)))[$mm-1];

      $dd='0'.$dd if length($dd)==1 && !$fullMonthName;
      $niceDate .= ' ' . $dd;
      $niceDate .= ',' if $fullMonthName;
      $niceDate .= ' '.$yy;
    }
  }

  if(!($flags->{hide_time})) {	#show time
    if ($flags->{compact}) { # if compact
      $niceDate .= '@' if length($niceDate);
    } else {
      $niceDate .= ' at ' if length($niceDate);
    }

    my $showAMPM='';
    if($flags->{local_time_12hr}) {
      if($hrs<12) {
        $showAMPM = ' AM';
        $hrs=12 if $hrs==0;
      } else {
        $showAMPM = ' PM';
        $hrs -= 12 unless $hrs==12;
      }
    }

    $hrs = '0'.$hrs if $flags->{leading_zeroes} and length($hrs)==1;
    $min = '0'.$min if length($min)==1;
    $niceDate .= $hrs.':'.$min;
    if (!($flags->{compact} or $flags->{hide_seconds})) { # if no compact show seconds
      $sec = '0'.$sec if length($sec)==1;
      $niceDate .= ':'.$sec;
    }	

    $niceDate .= $showAMPM if length($showAMPM);
  }

  $niceDate .= ' UTC' if length($niceDate) && ($flags->{show_utc});	#show UTC

  return $niceDate;
}

sub writeups_by_type_row
{
  my ($this, $row, $VARS, $oddrow) = @_;

  my $rowclass = "contentrow";
  $rowclass .= " oddrow" if $oddrow;

  my $rownode = $this->{db}->getNodeById($row->{node_id});

  my $authornode = $this->{db}->getNodeById($rownode->{author_user});
  my $parenttitle = $this->parenttitle_link($rownode, $authornode);
  my $wutypelink = $this->writeuptype_link($rownode);
  my $authorlink = $this->author_link($authornode);
  my $timedisplay = $this->parse_timestamp($rownode->{publishtime}, 
    $this->timestamp_preferences($VARS, ['hide_day_of_week','leading_zeroes']));
  return qq|<tr class="$rowclass"><td>$parenttitle $wutypelink</td><td>$authorlink</td><td align="right"><small>$timedisplay</small></tr>|;
}

sub get_html_rules
{
  return {
    'abbr' => {
      'lang' => 1,
      'title' => 1,
      '*' => 0
    },
    'acronym' => {
      'lang' => 1,
      'title' => 1,
      '*' => 0
    },
    'blockquote' => {
      'cite' => 1,
      '*' => 0
    },
    'ol' => {
      'type' => 1,
      'start' => 1,
      '*' => 0
    },
    'p' => {
      'align' => 1,
      '*' => 0
    },
    'q' => {
      'cite' => 1,
      '*' => 0
    },
    'table' => {
      'cellpadding' => 1,
      'border' => 1,
      'cellspacing' => 1,
      'cols' => 1,
      'frame' => 1,
      'width' => 1,
      '*' => 0
    },
    'td' => {
      'rowspan' => 1,
      'colspan' => 1,
      'align' => 1,
      'valign' => 1,
      'height' => 1,
      'width' => 1,
      '*' => 0
    },
    'th' => {
      'rowspan' => 1,
      'colspan' => 1,
      'align' => 1,
      'valign' => 1,
      'height' => 1,
      'width' => 1,
      '*' => 0
    },
    'tr' => {
      'align' => 1,
      'valign' => 1,
      '*' => 0
    },
    'ul' => {
      'type' => 1,
      '*' => 0
    },
    'b' => {
      '*' => 0
    },
    'big' => {
      '*' => 0
    },
    'br' => {
      '*' => 0
    },
    'hr' => {
      'width' => 1,
      '*' => 0
    },
    'caption' => {
      '*' => 0
    },
    'center' => {
      '*' => 0
    },
    'cite' => {
      '*' => 0
    },
   'dd' => {
      '*' => 0
    },
    'del' => {
      '*' => 0
    },
    "dl" => {
      '*' => 0
    },
    "dt" => {
      '*' => 0
    },
    "em" => {
      '*' => 0
    },
    "i" => {
      '*' => 0
    },
    "ins" => {
      '*' => 0
    },
    "kbd" => {
      '*' => 0
    },
    "li" => {
      "*" => 0
    },
    "s" => {
      "*" => 0
    },
    "samp" => {
      "*" => 0
    },
    "pre" => {
      "*" => 0
    },
    "small" => {
      "*" => 0
    },
    "strike" => {
      "*" => 0
    },
    "strong" => {
      "*" => 0
    },
    "sub" => {
      "*" => 0
    },
    "sup" => {
      "*" => 0
    },
    "tbody" => {
      "*" => 0
    },
    "thead" => {
      "*" => 0
    },
    "tt" => {
      "*" => 0
    },
    "u" => {
      "*" => 0
    },
    "var" => {
      "*" => 0
    },
    "h1" => {
      "align" => 1,
      "*" => 0
    },
    "h2" => {
      "align" => 1,
      "*" => 0
    },
    "h3" => {
      "align" => 1,
      "*" => 0
    },
    "h4" => {
      "align" => 1,
      "*" => 0
    },
    "h5" => {
      "align" => 1,
      "*" => 0
    },
    "h6" => {
      "align" => 1,
      "*" => 0
    },
    "code" => {
      "*" => 0
    }
  };
}

sub fisher_yates_shuffle
{
  my ($this, $array) = @_;

    my $i;
    for ($i = @$array; --$i; ) {
        my $j = int rand ($i+1);
        next if $i == $j;
        @$array[$i,$j] = @$array[$j,$i];
    }
    return $array;
}


1;


sub buildNotificationsData
{
  my ($this, $NODE, $USER, $VARS, $query) = @_;

  my $showSettings = !$$VARS{settings} && !($$NODE{title} eq 'Nodelet Settings' && $$NODE{type}{title} eq 'superdoc');

  # Get rendered notifications (pure data, no HTML)
  my $notifications = $this->getRenderedNotifications($USER, $VARS);

  return {
    notifications => $notifications,
    showSettings => $showSettings ? 1 : 0
  };
}

#############################################################################
# Helper method: Check if user can see a notification type
# Takes explicit $USER parameter instead of relying on global $USER
# This is used by getRenderedNotifications to avoid global state dependency
#############################################################################
sub _canseeNotification
{
  my ($this, $notification_id, $USER) = @_;

  my $notification = $this->{db}->getNodeById($notification_id);
  return 0 unless $notification;

  my $uid = $$USER{node_id} || $$USER{user_id};
  my $isCE = $this->isEditor($USER);
  my $isCoder = $this->inUsergroup($uid, "edev", "nogods") || $this->inUsergroup($uid, 'e2coders', "nogods");
  my $isChanop = $this->isChanop($uid, "nogods");

  return 0 if (!$isCE && ($$notification{description} =~ /node note/));
  return 0 if (!$isCE && ($$notification{description} =~ /new user/));
  return 0 if (!$isCE && ($$notification{description} =~ /(?:blanks|removes) a writeup/));
  return 0 if (!$isCE && ($$notification{description} =~ /review of a draft/));
  return 0 if (!$isChanop && ($$notification{description} =~ /chanop/));

  return 1;
}

sub getRenderedNotifications
{
  my ($this, $USER, $VARS) = @_;

  # Get user's notification subscriptions
  my $otherNotifications = "0";
  my $notificationList;

  if ($$VARS{settings})
  {
    my $settings = JSON::from_json($$VARS{settings});
    $notificationList = $settings->{notifications} if $settings;
    my @notify = ( );

    if ($notificationList && ref($notificationList) eq 'HASH')
    {
      for (keys %{$notificationList})
      {
        # Check if user can see this notification type
        # Use local method instead of htmlcode to avoid global $USER dependency
        next if !$this->_canseeNotification($_, $USER);
        push @notify, $_;
      }

      $otherNotifications = join(",",@notify) if scalar @notify;
    }
  }

  # Query notifications from database
  my $limit = 10;
  my $currentTime = time;
  my $sqlString = qq|
    SELECT notified.notification_id, notified.args, notified.notified_id
    , UNIX_TIMESTAMP(notified.notified_time) 'notified_time'
    , (hourLimit * 3600 - $currentTime + UNIX_TIMESTAMP(notified.notified_time)) AS timeLimit
    FROM notified
    INNER JOIN notification
    ON notification.notification_id = notified.notification_id
    LEFT OUTER JOIN notified AS reference
    ON reference.user_id = $$USER{user_id}
    AND reference.reference_notified_id = notified.notified_id
    AND reference.is_seen = 1
    WHERE
    (
      notified.user_id = $$USER{user_id}
      AND notified.is_seen = 0
    ) OR (
      notified.user_id IN ($otherNotifications)
      AND reference.is_seen IS NULL
    )
    HAVING (timeLimit > 0)
    ORDER BY notified_id DESC
    LIMIT $limit|;

  my $dbh = $this->{db}->getDatabaseHandle();
  my $db_notifieds = $dbh->selectall_arrayref($sqlString, {Slice => {}} );

  # Render each notification
  my @notifications = ();

  foreach my $notify (@$db_notifieds)
  {
    my $notification = $this->{db}->getNodeById($$notify{notification_id});
    my $argJSON = $$notify{args};
    $argJSON =~ s/'/\'/g;

    # Parse JSON args
    my $args = {};
    local $SIG{__DIE__} = sub { };
    my $eval_ok = eval { $args = JSON::from_json($argJSON); 1; };
    $args = {} unless $eval_ok;

    # Convert notification title to delegation function name
    my $notificationTitle = $notification->{title};
    $notificationTitle =~ s/[\s\-]/_/g;  # Replace spaces and hyphens with underscores
    $notificationTitle = lc($notificationTitle);

    # Look up delegation function
    my $renderNotification = Everything::Delegation::notification->can($notificationTitle);

    if (!$renderNotification)
    {
      # No delegation found - log error and skip
      $this->devLog("ERROR: Notification '$notification->{title}' (expected: $notificationTitle) has no delegation function");
      next;
    }

    # Check if notification is still valid (e.g., referenced content still exists)
    my $validityCheck = Everything::Delegation::notification->can($notificationTitle . "_is_valid");
    if ($validityCheck)
    {
      my $is_valid = $validityCheck->($this->{db}, $this, $args);
      if (!$is_valid)
      {
        # Notification is no longer valid - skip it
        # Optionally could auto-dismiss here, but for now just skip display
        next;
      }
    }

    # Render notification using delegation - returns plain text
    my $displayText = $renderNotification->($this->{db}, $this, $args);

    # Return structured data (no HTML rendering - pure React)
    push @notifications, {
      notified_id => $$notify{notified_id},
      text => $displayText,  # Plain text with [bracket] links
      timestamp => $$notify{notified_time}
    };
  }

  return \@notifications;
}

#############################################################################
# Helper method to generate bracket link from node_id
# Used by notification delegation functions
# Returns a link for ParseLinks to convert to HTML. Titles are shared between types ("root" can be
# a user and an e2node), so anything but an e2node says which it is: [Node Title[type]], and a
# writeup goes by its e2node and author.
#############################################################################

sub bracketLink
{
  my ($this, $node_id) = @_;
  return '' unless $node_id;

  my $node = $this->{db}->getNodeById($node_id);
  return '' unless $node;

  my $type = $node->{type}{title};
  return "[$node->{title}]" if $type eq 'e2node';

  if($type eq 'writeup')
  {
    my $parent = $this->{db}->getNodeById($node->{parent_e2node});
    my $author = $this->{db}->getNodeById($node->{author_user});
    return "[$parent->{title}\[by $author->{title}]|$node->{title}]" if $parent && $author;
  }

  return "[$node->{title}\[$type]]";
}

sub buildForReviewData
{
  my ($this, $USER) = @_;

  # Only show to editors
  my $isEditor = $this->isEditor($USER);
  return { isEditor => 0 } unless $isEditor;

  # Get drafts from DataStash (already JSON-safe)
  my $drafts = $this->{db}->stashData("reviewdrafts");

  # Return structured data for React (no HTML generation)
  return {
    isEditor => 1,
    drafts => $drafts
  };
}

sub xml_escape
{
  my ($this, $str) = @_;
  return unless defined $str;

  # Escape XML special characters using HTML entity convention
  $str =~ s/\&/\&amp\;/g;
  $str =~ s/\</\&lt\;/g;
  $str =~ s/\>/\&gt\;/g;

  return $str;
}

sub xml_unescape
{
  my ($this, $str) = @_;
  return unless defined $str;

  # Unescape XML entities
  $str =~ s/\&amp\;/\&/g;
  $str =~ s/\&lt\;/\</g;
  $str =~ s/\&gt\;/\>/g;

  return $str;
}

sub create_short_url
{
  my ($this, $node) = @_;

  my $node_id = ref($node) eq 'HASH' ? $node->{node_id} : $node->node_id;

  # Characters for encoding (excludes similar-looking chars)
  my @encodeChars = qw/
    a   c d e f   h     k   m n o     r s t u   w x   z
    A B C D E F G H   J K L M N   P Q R   T U V W X Y Z
      2 3 4     7 8 9
  /;

  # Encode node_id to short string
  my $encode_int = sub {
    my $val = shift;
    my $result = '';

    while ($val != 0) {
      my $next_char_value = $val % scalar(@encodeChars);
      my $next_char = $encodeChars[$next_char_value];
      $result = $next_char . $result;
      $val = int($val / scalar(@encodeChars));
    }

    $result = '0' if $result eq '';
    return $result;
  };

  my $short_string = $encode_int->($node_id);
  my $short_url = 'https://' . $Everything::CONF->canonical_web_server . '/s/' . $short_string;

  return $short_url;
}

# Get categories containing a node with prev/next navigation
# Returns arrayref of category hashes, each with:
#   node_id, title, author_user, author_username, is_public
#   prev_node (hashref with node_id, title, type or undef)
#   next_node (hashref with node_id, title, type or undef)
#   position (1-indexed position in category)
#   total (total items in category)
sub get_node_categories
{
  my ($this, $node_id) = @_;

  return [] unless $node_id;

  my $db = $this->{db};
  my $guest_user_id = $Everything::CONF->guest_user;

  # Get the category linktype
  my $category_linktype = $db->getNode('category', 'linktype');
  return [] unless $category_linktype;
  my $linktype_id = $category_linktype->{node_id};

  # Get all categories containing this node
  my $sql = "SELECT c.node_id, c.title, c.author_user, u.title AS author_username
    FROM links l
    JOIN node c ON l.from_node = c.node_id
    LEFT JOIN node u ON c.author_user = u.node_id
    WHERE l.to_node = ? AND l.linktype = ?
    ORDER BY c.title";

  my $dbh = $db->getDatabaseHandle();
  my $ds = $dbh->prepare($sql);
  $ds->execute($node_id, $linktype_id);

  my @categories = ();
  while (my $row = $ds->fetchrow_hashref) {
    my $is_public = $row->{author_user} == $guest_user_id ? 1 : 0;

    # Get prev/next navigation within this category
    my $nav = $this->_get_category_navigation($row->{node_id}, $node_id, $linktype_id);

    push @categories, {
      node_id => $row->{node_id},
      title => $row->{title},
      author_user => $row->{author_user},
      author_username => $row->{author_username},
      is_public => $is_public,
      prev_node => $nav->{prev},
      next_node => $nav->{next},
      position => $nav->{position},
      total => $nav->{total}
    };
  }

  return \@categories;
}

# Internal helper: Get prev/next navigation for a node within a category
sub _get_category_navigation
{
  my ($this, $category_id, $node_id, $linktype_id) = @_;

  my $dbh = $this->{db}->getDatabaseHandle();

  # Get all members of this category ordered by food value
  my $sql = "SELECT l.to_node, n.title, nt.title AS node_type
    FROM links l
    JOIN node n ON l.to_node = n.node_id
    JOIN node nt ON n.type_nodetype = nt.node_id
    WHERE l.from_node = ? AND l.linktype = ?
    ORDER BY l.food ASC, n.title ASC";

  my $ds = $dbh->prepare($sql);
  $ds->execute($category_id, $linktype_id);

  my @members = ();
  my $current_idx = -1;
  my $idx = 0;

  while (my $row = $ds->fetchrow_hashref) {
    push @members, {
      node_id => $row->{to_node},
      title => $row->{title},
      type => $row->{node_type}
    };
    if ($row->{to_node} == $node_id) {
      $current_idx = $idx;
    }
    $idx++;
  }

  my $total = scalar @members;
  my $prev = undef;
  my $next = undef;

  if ($current_idx > 0) {
    $prev = $members[$current_idx - 1];
  }
  if ($current_idx >= 0 && $current_idx < $total - 1) {
    $next = $members[$current_idx + 1];
  }

  return {
    prev => $prev,
    next => $next,
    position => $current_idx + 1,  # 1-indexed for display
    total => $total
  };
}

#############################################################################
# Extracted from Everything::Delegation::htmlcode (the last delegation holdout).
# These were htmlcode("name", ...) snippets; they are now real, unit-tested methods.
#############################################################################

# Gravatar hash for a user: the MD5 of their lowercased, trimmed email -- their
# gravatar_email uservar if set, else the <title>@chat.everything2.com default.
# Accepts a user id or hashref. (was htmlcode 'getGravatarMD5')
sub getGravatarMD5
{
  my ($self, $user) = @_;
  $user = $self->{db}->getNodeById($user) unless ref $user;
  return unless ref $user;

  my $default_email = "$$user{title}\@chat.everything2.com";
  my $email = $self->{db}->sqlSelect("setting_value", "uservars",
    "user_id = $$user{user_id} AND setting_name = 'gravatar_email'");

  $email = $default_email unless defined $email;
  $email = lc $email;
  $email =~ s/^\s+|\s+$//g;

  return md5_hex($email);
}

# Format an epoch as a human-readable datetime string ("Monday, January 1, 2026 at
# 13:05:00"). $show_server forces server (UTC) time; otherwise the user's localTime*
# VARS shift and 12-hour-format it. $vars is the user's VARS hashref.
# (was htmlcode 'DateTimeLocal'; the old comma-string arg form is gone.)
sub DateTimeLocal
{
  my ($self, $use_time, $show_server, $vars) = @_;
  $vars ||= {};

  my $calc_time = defined($use_time) && length($use_time) ? $use_time : time;
  if (!$show_server && $vars->{localTimeUse})
  {
    $calc_time += $vars->{localTimeOffset} if exists $vars->{localTimeOffset};
    $calc_time += 3600 if $vars->{localTimeDST};  # naive DST: +1 hour
  }

  my @months = qw(January February March April May June July August September October November December);
  my ($sec, $min, $hour, $mday, $mon, $year, $wday) = localtime($calc_time);
  my $result = ('Sun','Mon','Tues','Wednes','Thurs','Fri','Satur')[$wday] . 'day, '
    . $months[$mon] . ' ' . $mday . ', ' . (1900 + $year) . ' at ';

  my $show_ampm = '';
  if ($vars->{localTime12hr})
  {
    if ($hour < 12) { $show_ampm = ' AM'; $hour = 12 if $hour == 0; }
    else            { $show_ampm = ' PM'; $hour -= 12 unless $hour == 12; }
  }

  $min = '0' . $min if length($min) == 1;
  $sec = '0' . $sec if length($sec) == 1;
  $result .= $hour . ':' . $min . ':' . $sec;
  $result .= $show_ampm if length($show_ampm);

  return $result;
}

# True (1) if the current UTC date matches a named special date: afd (Apr 1),
# halloween (Oct 31), xmas (Dec 25), nye (Dec 31), nyd (Jan 1). An optional trailing
# year pins it (e.g. 'xmas2025'). $now is an optional DateTime (UTC) for testing.
# (was htmlcode 'isSpecialDate')
sub isSpecialDate
{
  my ($self, $d, $now) = @_;
  return 0 unless defined $d && length $d;

  my $dt   = $now || DateTime->now(time_zone => "UTC");
  my $year = $dt->year();
  my $mday = $dt->mday();
  my $mon  = $dt->month() - 1;  # 0 = January .. 11 = December (match the original)

  $d = "\L$d";  # case-insensitive
  my $y = ($d =~ /(\d+)$/) ? $1 : 0;  # optional year pin

  if    ($d =~ /^afd/)       { return 1 if $mon == 3  && $mday == 1  && ($y ? $y == $year : 1); }
  elsif ($d =~ /^halloween/) { return 1 if $mon == 9  && $mday == 31 && ($y ? $y == $year : 1); }
  elsif ($d =~ /^xmas/)      { return 1 if $mon == 11 && $mday == 25 && ($y ? $y == $year : 1); }
  elsif ($d =~ /^nye/)       { return 1 if $mon == 11 && $mday == 31 && ($y ? $y == $year : 1); }
  elsif ($d =~ /^nyd/)       { return 1 if $mon == 0  && $mday == 1  && ($y ? $y == $year : 1); }

  return 0;
}

# Count of a user's cooled writeups (the "C!" count). (was htmlcode 'coolcount')
sub coolcount
{
  my ($self, $user_id) = @_;
  return $self->{db}->sqlSelect(
    "count(*)",
    "coolwriteups JOIN node ON coolwriteups_id = node_id",
    "author_user=$user_id and type_nodetype=117",
  );
}

# Recursively flatten a usergroup (id or hashref) to its member user node_ids --
# sub-usergroups are expanded, not included. (was htmlcode 'explode_ug')
sub explode_ug
{
  my ($self, $ug) = @_;
  $ug = $self->{db}->getNodeById($ug) if !ref($ug) && $ug =~ /\A\d+\z/;
  return () unless ref $ug;

  my @result;
  foreach my $id ( @{ $ug->{group} || [] } )
  {
    my $node = $self->{db}->getNodeById($id) or next;
    if ( ( $node->{type}{title} || '' ) eq 'user' )
    {
      push @result, $id;
    }
    else
    {
      push @result, $self->explode_ug($id);
    }
  }
  return @result;
}

# A usergroup (id or hashref) -> comma-separated string of its member user_ids,
# recursively flattened. (was htmlcode 'usergroupToUserIds')
sub usergroupToUserIds
{
  my ($self, $ug) = @_;
  my @uids = $self->explode_ug($ug);
  my $out = "@uids";
  $out =~ s/ /,/g;
  return $out;
}

1;
