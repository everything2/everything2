package Everything::Configuration;

use strict;
use warnings;
use Everything::S3::BucketConfig;
use Everything::Constants;
use Carp qw(croak);
use Paws;
use LWP::UserAgent;
use JSON;
use namespace::autoclean;
use Config;
use Sub::Util ();
use Sys::Hostname ();

# What can differ between the sites the code runs on. Each setting is a method; its value comes from the
# configuration file or, failing that, from here. It's a plain class holding a hash, so that a test can
# change one for a while: local $Everything::CONF->{environment} = 'production'.

my %DEFAULT;

# A sub is called when the configuration is made
sub _setting
{
  my ($name, $default) = @_;
  $DEFAULT{$name} = $default;
  return _reader($name, sub { return $_[0]->{$name} });
}

# Worked out the first time it's asked for
sub _lazy_setting
{
  my ($name, $build) = @_;
  return _reader($name, sub { my ($self) = @_; return $self->{$name} //= $build->($self) });
}

sub _reader
{
  my ($name, $code) = @_;
  no strict 'refs';    ## no critic (ProhibitNoStrict)
  *{__PACKAGE__ . "::$name"} = Sub::Util::set_subname(__PACKAGE__ . "::$name", $code);
  return;
}

_setting configfile => undef;
_setting configdir => '/etc/everything';
_setting site_url => 'https://everything2.com';
_setting guest_user => Everything::Constants->GUEST_USER;

_lazy_setting infected_ips => \&_build_infected;
_setting default_style => 'Kernel Blue';

# Database options
# TODO: Rename this to be something that makes it clear that it is the database user
_setting everyuser => 'everyuser';
# TODO: Rename this to be something that makes it clear that it is the database password
_lazy_setting everypass => \&_build_everypass;
_setting everything_dbserv => sub { $ENV{E2_DBSERV} || 'localhost' };
_setting everything_dbport => 3306;
# A query that fails stops what asked for it. E2_STOP_ON_QUERY_ERROR=0 only logs it, and carries on
_setting stop_on_query_error => sub { return ( $ENV{E2_STOP_ON_QUERY_ERROR} // 1 ) ? 1 : 0 };

_setting database => 'everything';

_setting cookiepass => 'userpass';

_setting canonical_web_server => 'localhost';

_setting homenode_image_host => 'hnimagew.everything2.com';

# SMTP options
_setting mail_from => 'accounthelp@everything2.com';

_setting nodecache_size => 1300;

_setting environment => 'development';

_setting s3 => sub { {
  "homenodeimages" => Everything::S3::BucketConfig->new("bucket" => "hnimagew.everything2.com"),
  "deployedassets" => Everything::S3::BucketConfig->new("bucket" => "deployed.everything2.com"),
  "nodebackup" => Everything::S3::BucketConfig->new("bucket" => "nodebackup.everything2.com"),
  "sitemap" => Everything::S3::BucketConfig->new("bucket" => "sitemap.everything2.com"),
  "writeup_export" => Everything::S3::BucketConfig->new("bucket" => "e2-writeup-exports"),
  # One-off maintenance-job scripts (#4282). The SINGLE bucket run_s3_job.pl reads
  # from. Lock s3:PutObject to admins; the e2app task role gets read-only.
  "jobs" => Everything::S3::BucketConfig->new("bucket" => "e2-maintenance-jobs") }};

_lazy_setting assets_location => \&_build_assets_location;

_lazy_setting current_region => \&_build_current_region;

_setting static_nodetypes => 1;

_setting clean_search_words_aggressively => 1;

_setting search_row_limit => 200;

_setting chatter_time_window_minutes => 5;

_setting logdirectory => '/var/log/everything';

_setting use_local_assets => '0';

# Halloween mode testing - set to 1 to force Halloween features (costumes, etc.) regardless of date
_setting force_halloween_mode => 0;

_setting github_url => 'https://github.com/everything2/everything2';
_lazy_setting last_commit => \&_build_last_commit;

# Root directory of the Everything2 application
_setting everything_root => '/var/everything';

# static_cache: Types that NEVER need version checks - only change via deployment.
# These are "code nodes" where the database row identifies which Perl module to run.
# Changes to these require an ECS task restart to take effect.
_setting static_cache => sub { {
  # Core type definitions
  "nodetype" => 1,
  "writeuptype" => 1,
  "linktype" => 1,
  "sustype" => 1,

  # Structural/template types
  "nodelet" => 1,
  "container" => 1,
  "theme" => 1,
  # Stylesheets are deploy-managed: CSS is file-backed (www/css/<id>.css, served
  # via /css/), the node's doctext is empty, and there's no runtime edit path
  # except gods-only BasicEdit (which can't change the served CSS). So they only
  # change on a code push -> never need a per-request version check (#4419).
  "stylesheet" => 1,

  # Code-backed types (delegation modules)
  "htmlcode" => 1,
  "maintenance" => 1,

  # Code-backed document types (Page/Controller classes)
  "fullpage" => 1,
  "superdoc" => 1,
  "superdocnolinks" => 1,
  "restricted_superdoc" => 1,
  "oppressor_superdoc" => 1,
  "ticker" => 1,
  "jsonexport" => 1,

  # Other code-controlled types
  "achievement" => 1,
} };

# permanent_cache: Types that are cached permanently (never evicted by LRU)
# but still need version checks because they can change at runtime.
_setting permanent_cache => sub { {
  "usergroup" => 1,
  "setting" => 1,
  "datastash" => 1,
  "room" => 1,
} };

_setting nosearch_words => sub { {
  "a" => 1,
  "an" => 1,
  "and" => 1,
  "are" => 1,
  "at" => 1,
  "definition" => 1,
  "everything" => 1,
  "for" => 1,
  "if" => 1,
  "in" => 1,
  "is" => 1,
  "it" => 1,
  "my" => 1,
  "new" => 1,
  "node" => 1,
  "not" => 1,
  "of" => 1,
  "on" => 1,
  "that" => 1,
  "the" => 1,
  "thing" => 1,
  "this" => 1,
  "to" => 1,
  "we" => 1,
  "what" => 1,
  "why" => 1,
  "with" => 1,
  "writeup" => 1,
  "you" => 1,
  "your" => 1
} };

_setting create_room_level => 5;
_setting maintenance_message => sub { $ENV{E2_MAINTENANCE_MESSAGE} || "" };
_setting writeuplowrepthreshold => '-8';
_setting google_ads_badnodes => sub { [] };
_setting google_ads_badwords => sub { [
  "pussy",
  "fleshlight",
  "thrush",
  "hentai",
  "heroin",
  "kike",
  "vibrator",
  "boob",
  "breast",
  "butt",
  "ass",
  "lesbian",
  "cock",
  "dick",
  "penis",
  "sex",
  "oral",
  "anal",
  "drug",
  "pot",
  "weed",
  "crack",
  "cocaine",
  "fuck",
  "wank",
  "whore",
  "vagina",
  "vaginal",
  "vag",
  "cunt",
  "tits",
  "titty",
  "twat",
  "shit",
  "slut",
  "snatch",
  "queef",
  "queer",
  "poon",
  "prick",
  "puss",
  "orgasm",
  "nigg",
  "nuts",
  "muff",
  "motherfuck",
  "jizz",
  "hell",
  "homo",
  "handjob",
  "fag",
  "dildo",
  "dick",
  "clit",
  "cum",
  "bitch",
  "rape",
  "ejaculate",
  "bsdm",
  "fisting",
  "balling",
  "pornography",
  "blowjob",
  "masturbation",
  "fetish",
  "suicide",
  "cunnilingus"
] };

# reCAPTCHA Enterprise configuration
# API key for server-side verification (from GCP Console -> APIs & Services -> Credentials)
_lazy_setting recaptcha_enterprise_api_key => \&_build_recaptcha_api_key;
# GCP Project ID (public, used in API URL)
_setting recaptcha_enterprise_project_id => 'everything2-production';
# Site key (public, used in browser)
_setting recaptcha_v3_public_key => '6LeF2BwsAAAAAMrkwFG7CXJmF6p0hV2swBxYfqc2';
# Legacy v3 secret key - kept for backward compatibility but no longer used
_lazy_setting recaptcha_v3_secret_key => \&_build_recaptcha;

_setting login_location => '/node/superdoc/login';


_setting blacklist_interval => '3 MONTH';

_setting site_description => 'Everything2 is a collection of user-submitted writings about more or less everything';

_setting site_name => 'Everything2';
_setting create_new_user => '2072173';
_setting default_guest_node => '2030780';

_setting default_nodelets => sub{[
  Everything::Constants->NODELET_EPICENTER,
  Everything::Constants->NODELET_MESSAGES,
  Everything::Constants->NODELET_CHATTERBOX,
  Everything::Constants->NODELET_OTHERUSERS,
  Everything::Constants->NODELET_NEWWRITEUPS,
  Everything::Constants->NODELET_READTHIS,
  Everything::Constants->NODELET_VITALS,
  Everything::Constants->NODELET_CURRENTUSERPOLL
]};

_setting supported_nodelets => sub{[
  Everything::Constants->NODELET_FORREVIEW,
  Everything::Constants->NODELET_MESSAGES,
  Everything::Constants->NODELET_MOSTWANTED,
  Everything::Constants->NODELET_NOTIFICATIONS,
  Everything::Constants->NODELET_USERGROUPWRITEUPS,
  Everything::Constants->NODELET_NEWLOGS,
  Everything::Constants->NODELET_CURRENTUSERPOLL,
  Everything::Constants->NODELET_NOTELET,
  Everything::Constants->NODELET_RECENTNODES,
  Everything::Constants->NODELET_READTHIS,
  Everything::Constants->NODELET_STATISTICS,
  Everything::Constants->NODELET_EVERYTHINGDEVELOPER,
  Everything::Constants->NODELET_PERSONALLINKS,
  Everything::Constants->NODELET_VITALS,
  Everything::Constants->NODELET_NEWWRITEUPS,
  Everything::Constants->NODELET_RANDOMNODES,
  Everything::Constants->NODELET_CHATTERBOX,
  Everything::Constants->NODELET_OTHERUSERS,
  Everything::Constants->NODELET_EPICENTER,
  Everything::Constants->NODELET_QUICKREFERENCE,
  Everything::Constants->NODELET_FAVORITENODERS,
  Everything::Constants->NODELET_CATEGORIES,
  Everything::Constants->NODELET_NEGLECTEDDRAFTS
]};

_setting guest_nodelets => sub {[
  Everything::Constants->NODELET_SIGNIN,
  Everything::Constants->NODELET_RECOMMENDEDREADING,
  Everything::Constants->NODELET_NEWWRITEUPS
]};

_setting default_node => '124';
_setting default_duplicates_node => '382987';
# not_found_node resolves to search_results (the Findings: page). The old "Nothing Found"
# superdoc (668164) was tombed in #1801, but this config + HTML.pm kept loading it, so a
# search with no matches 500'd with "NO NODE!" for ~3 years (#4382). Findings now renders
# the no-results case ("We couldn't find anything for ...").
_lazy_setting not_found_node => sub { $_[0]->search_results };
_setting search_results => '1140332';
_setting permission_denied => '104';
_setting user_settings => '108';
_setting guest_link => '2014296';

_setting maintenance_nodes => sub {[379710,364471,596824,171917,368049,174079,1428471]};

_setting logged_in_threshold => 240;
_setting chatterbox_cleanup_threshold => 500;
_setting room_cleanup_threshold => 60*60*24*90;

_setting always_keep_rooms => sub {["Valhalla", "Political Asylum", "M-Noder Washroom", "Noders Nursery", "Debriefing Room"]};

_setting architecture => \&_build_architecture;

_lazy_setting server_hostname => \&_build_server_hostname;

# new() reads the file for this environment, new($file) that one; new(name => value) takes the values given,
# over those of any configfile among them
sub new
{
  my $class = shift;

  my $configfile;
  my $args;
  my $config = {};

  my $override = "/etc/everything/override_configuration";
  my $environment = "production";
  if(@_ == 0)
  {
    my $currentdir = "";
    foreach my $dir(@INC)
    {
      if(-e "$dir/Everything.pm")
      {
        $currentdir = $dir;
	last;
      }
    }

    if(-e $override)
    {
      my $fh;
      if(open $fh,'<',$override)
      {
        local $/ = undef;
	my $override_data = <$fh>;
	close $fh;

	$environment = $override_data;
      }else{
        croak("Could not open override file: '$override': $!");
      }
    }

  chomp $environment;

  my $variance = '';
  if(defined($ENV{'E2_DOCKER'}) and $ENV{'E2_DOCKER'} eq 'development')
  {
    $environment = "development";
    $variance = '-docker';
  }
  $configfile = "$currentdir/../etc/$environment$variance.json";
  }elsif((@_ == 1) and (!(ref $_[0])))
  {
    # If there is one arg, assume it is the configfile
    $configfile = $_[0];
  }else{
    # Otherwise it is a hashref or more than one arg
    if(!ref $_[0])
    {
      $args = {@_};
    }else{
      $args = $_[0];
    }

    $configfile = $args->{configfile};
  }


  if($configfile)
  {
    my ($json_handle, $json_data);
    if(open $json_handle,'<',$configfile)
    {
      local $/ = undef;
      $json_data = <$json_handle>;
    }else{
      croak("Could not open configuration file '$configfile': $!");
    }

    close $json_handle;
    $config = JSON::from_json($json_data);
    $config->{configfile} = $configfile;
  }

  # Stash the environment in
  $config->{environment} = $environment;

  # Temporary workaround until keys work correctly
  delete $config->{s3};

  # If alternate keys, overwrite config file keys
  foreach my $arg (keys %$args)
  {
    $config->{$arg} = $args->{$arg};
  }

  my %default = map { $_ => ref $DEFAULT{$_} eq 'CODE' ? $DEFAULT{$_}->() : $DEFAULT{$_} } keys %DEFAULT;
  return bless { %default, %$config }, $class;
}

sub _build_everypass
{
  my ($self) = @_;

  my $pass = $self->_filesystem_default('database_password_secret', '');
  if($pass eq '' and $self->environment eq 'production')
  {
    # Suppress DIE handler for Paws calls - internal eval errors shouldn't trigger global handler
    local $SIG{__DIE__} = sub { };

    my $service = eval { Paws->service('SecretsManager', region => $self->current_region) };
    return $pass unless $service;

    my $secrets_list = eval { $service->ListSecrets };
    return $pass unless $secrets_list && $secrets_list->SecretList;

    foreach my $secret(@{$secrets_list->SecretList})
    {
      if($secret->Name eq "E2DBMasterPassword")
      {
        my $secret_value = eval { $service->GetSecretValue(SecretId => $secret->ARN) };
        if ($secret_value && $secret_value->SecretString) {
          my $secret_data = from_json($secret_value->SecretString);
          $pass = $secret_data->{password};
        }
      }
    }
  }
  return $pass;
}

sub _build_recaptcha
{
  my ($self) = @_;
  return $self->_filesystem_default('recaptcha_v3_secret','');
}

sub _build_recaptcha_api_key
{
  my ($self) = @_;
  return $self->_filesystem_default('recaptcha_enterprise_api_key','');
}

sub _filesystem_json_default
{
  my ($self, $location, $default) = @_;
  $default = $self->_filesystem_default($location,$default);

  if(not defined $default or $default eq '')
  {
    return [];
  }else{
    return JSON::from_json($default);
  }
}
sub _build_infected
{
  my ($self) = @_;

  return $self->_filesystem_json_default('infected_ips_secret','');
}

sub _filesystem_default
{
  my ($self, $location, $default) = @_;

  my $secretfile = $self->configdir."/$location";

  if(-e $secretfile)
  {
    if(open(my $fh, "<", $secretfile))
    {
      local $/ = undef;
      $default = <$fh>;
      close $fh;
    }else{
      croak("Could not open secret file on disk: $secretfile: $!");
    }
  }
  chomp($default);
  return $default
}

# TODO: Make this a mixin
sub _build_current_region
{
  my ($self) = @_;

  my $region = $ENV{'AWS_REGION'} || $ENV{'AWS_DEFAULT_REGION'};
  return $region if(defined($region) and $region ne '');
  my $ua = LWP::UserAgent->new(timeout => 2);
  my $resp = $ua->get('http://169.254.169.254/latest/meta-data/placement/availability-zone');
  if($resp->is_success)
  {
    my $az = $resp->decoded_content;
    $az =~ s/[a-z]$//g;
    $region = $az;
  }
  $region = "us-west-2" if(not defined($region));
  return $region;
}

sub _build_last_commit
{
  my ($self) = @_;
  my $commit = undef;
  if(open my $fh, "<", "/etc/everything/last_commit")
  {
    local $/ = undef;
    $commit = <$fh>;
  }
  $commit = "HEAD" if not defined($commit);
  chomp($commit);
  return $commit;
}

sub _build_assets_location
{
  my ($self) = @_;
  return "https://s3-".$self->current_region.".amazonaws.com/".$self->s3->{deployedassets}->bucket."/".$self->last_commit;
}

sub last_commit_short
{
  my ($self) = @_;
  return substr($self->last_commit,0,7);
}

sub is_production
{
  my ($self) = @_;
  return $self->environment eq 'production';
}

sub is_development
{
  my ($self) = @_;
  return $self->environment eq 'development';
}

sub _build_architecture
{
  my ($self) = @_;

  my $arch = $Config{archname};
  $arch =~ s/-.*//g;
  return $arch;
}

sub _build_server_hostname
{
  my ($self) = @_;
  my $hostname = Sys::Hostname::hostname;
  $hostname =~ s/\..*//;
  return $hostname;
}

1;
