#!/usr/bin/perl -w

use strict;
use warnings;
use Everything;
use Paws;
use Everything::Log;
package Everything::S3;

sub new
{
	my ($class, $s3type) = @_;

	return if not defined $s3type;
	my $this = {};
	if(exists($Everything::CONF->s3->{$s3type}))
	{
		foreach my $value (qw/bucket/)
		{
			if(defined($Everything::CONF->s3->{$s3type}->$value))
			{
				$this->{$value} = $Everything::CONF->s3->{$s3type}->$value;
			}
		}
	}else{
		return;
	}

	# Suppress DIE handler for Paws calls - internal eval errors shouldn't trigger global handler
	local $SIG{__DIE__} = sub { };
	# Paws::S3 warns "not stable / supported" when it loads, which happens inside
	# Paws->service below; without this the warn handler logs it as an app error.
	local $ENV{'PAWS_SILENCE_UNSTABLE_WARNINGS'} = 1;
	$this->{s3} = eval { Paws->service('S3', region => $Everything::CONF->current_region) };
	return unless defined($this->{s3});

	return bless $this,$class;
}

sub upload_data
{
	my ($this, $name, $data, $properties) = @_;

	my @ct = ();
	if(exists($properties->{content_type}))
	{
          @ct = (ContentType => $properties->{content_type});
	}
	push @ct, (CacheControl => $properties->{cache_control}) if exists($properties->{cache_control});
	# Suppress DIE handler for Paws calls
	local $SIG{__DIE__} = sub { };
	my $result = eval { $this->{s3}->PutObject(Bucket => $this->{bucket}, Key => $name, Body => $data, @ct) };
	if(not $result)
	{
		# Surface the failure instead of swallowing it silently -- a swallowed PutObject
		# error is exactly how a broken sitemap/export job reports success while writing
		# nothing. The caller still receives undef and decides whether to fail.
		my $failure = "Everything::S3::upload_data failed: bucket=".($this->{bucket}//'?')." key=".($name//'?').": ".($@||'unknown error');
		Everything::Log->to_file($failure);
		# That is a file inside the container; warn reaches e2-app-errors in production.
		warn "$failure\n";
	}
	return $result;
}

sub get_key
{
	my ($this, $key) = @_;
	# Suppress DIE handler for Paws calls
	local $SIG{__DIE__} = sub { };
	if(my $get_object_output = eval { $this->{s3}->GetObject(Bucket => $this->{bucket}, Key => $key) })
	{
          return $get_object_output->Body;
	}
}

1;
