use Object::Pad;

class Everything::API::client_errors :isa(Everything::API);

use namespace::autoclean;
use JSON;
use Encode qw(decode_utf8);
use Paws;
use Try::Tiny;
use Readonly;

=head1 NAME

Everything::API::client_errors - Client-side error reporting API

=head1 DESCRIPTION

Receives and logs error reports from client-side JavaScript when users
encounter problems. This helps debug issues that don't appear in server logs.

In production, errors are written to CloudWatch Logs (/aws/e2/client-errors).
In development, errors are written via devLog.

=head1 ENDPOINTS

=head2 POST /api/client_errors

Report a client-side error.

Request body:
{
  "error_type": "api_error|js_error|network_error",
  "message": "Error message",
  "context": {
    "url": "current page URL",
    "action": "what user was doing",
    "request_url": "API endpoint that failed (if applicable)",
    "response_status": 200,
    "response_body": "response content (truncated)"
  },
  "stack": "JavaScript stack trace (optional)",
  "user_agent": "browser UA string"
}

Browsers also post script policy reports here (Everything::Router::script_policy):
{ "csp-report": { "effective-directive", "blocked-uri", "document-uri", ... } }
These are logged with the error_type "policy_violation". Ones caused by browser
extensions are dropped.

Crawlers often load only part of a page, so their policy reports and failed script loads are
dropped too. Any other error a crawler runs into is kept: it can be a real one.

=cut

# CloudWatch Logs configuration
Readonly my $LOG_GROUP_NAME => '/aws/e2/client-errors';
Readonly my $LOG_STREAM_PREFIX => 'client-errors-';

# Rate limiting: max errors per IP per time window
Readonly my $RATE_LIMIT_MAX => 10;        # max 10 errors
Readonly my $RATE_LIMIT_WINDOW => 60;     # per 60 seconds

Readonly my $CRAWLER => qr/bot\b|crawler|spider|meta-(?:externalagent|externalfetcher|webindexer)|facebookexternalhit/i;

# In-memory rate limit tracking (resets on server restart, which is fine)
my %rate_limit_cache;

sub routes {
    return {
        '/' => 'report_error'
    };
}

sub report_error {
    my ($self, $REQUEST) = @_;

    # Only accept POST
    my $method = lc($REQUEST->request_method());
    unless ($method eq 'post') {
        return [
            $self->HTTP_UNIMPLEMENTED,
            { success => 0, error => 'method_not_allowed' }
        ];
    }

    # Get client IP early for rate limiting. Use $REQUEST->get_ip (Everything::ClientAddress,
    # the single client address resolved from X-Forwarded-For + REMOTE_ADDR); the
    # old $REQUEST->cgi->http()/->remote_addr() are CGI.pm methods the
    # Plack-backed request doesn't implement -- they died on every report under
    # PSGI, silently killing client-error logging. #4345-adjacent (Plack fix)
    my $client_ip = $REQUEST->get_ip() || 'unknown';

    # Check rate limit
    if ($self->_is_rate_limited($client_ip)) {
        return [
            $self->HTTP_OK,  # Return 200 so bots don't know they're blocked
            { success => 1, rate_limited => 1 }
        ];
    }

    my $postdata = $REQUEST->POSTDATA;

    # Handle empty or missing POST data
    unless ($postdata && length($postdata)) {
        return [
            $self->HTTP_BAD_REQUEST,
            { success => 0, error => 'empty_request_body' }
        ];
    }

    # do NOT decode_utf8 - decode_json expects UTF-8 bytes

    my $data;
    my $json_ok = eval {
        $data = JSON::decode_json($postdata);
        1;
    };

    unless ($json_ok && $data) {
        return [
            $self->HTTP_BAD_REQUEST,
            { success => 0, error => 'invalid_json' }
        ];
    }

    if (ref $data eq 'HASH' && ref $data->{'csp-report'} eq 'HASH') {
        $data = $self->_from_policy_report($data->{'csp-report'});
        return [$self->HTTP_OK, { success => 1 }] unless $data;
    }

    # Validate required fields
    my $error_type = $data->{error_type} || 'unknown';
    my $message = $data->{message} || '';

    unless ($message) {
        return [
            $self->HTTP_BAD_REQUEST,
            { success => 0, error => 'message_required' }
        ];
    }

    # Sanitize and truncate fields
    $error_type = substr($error_type, 0, 50);
    $message = substr($message, 0, 2000);

    my $context = $data->{context} || {};
    my $stack = $data->{stack} || '';
    $stack = substr($stack, 0, 4000);

    my $user_agent = $data->{user_agent} || $REQUEST->cgi->user_agent() || '';
    $user_agent = substr($user_agent, 0, 500);

    return [$self->HTTP_OK, { success => 1 }]
        if $user_agent =~ $CRAWLER
        && ($error_type eq 'policy_violation' || $message =~ /Loading (?:CSS )?chunk \S+ failed/);

    # Get user info
    my $user = $REQUEST->user;
    my $user_id = $user->is_guest ? 0 : $user->node_id;
    my $username = $user->is_guest ? 'guest' : $user->title;

    # Truncate client_ip for storage
    $client_ip = substr($client_ip, 0, 45);

    # The build the page came from: older than build_id if it was open during a deployment
    my $page_build = $data->{page_build_id};
    $page_build = defined $page_build && $page_build =~ /\A([0-9a-f]{7})[0-9a-f]*\z/ ? $1 : 'unknown';

    # Build log entry
    my $log_entry = {
        timestamp => time() * 1000, # milliseconds for CloudWatch
        error_type => $error_type,
        message => $message,
        context => $context,
        stack => $stack,
        user_id => $user_id,
        username => $username,
        user_agent => $user_agent,
        client_ip => $client_ip,
        build_id => $self->CONF->last_commit_short || 'unknown',
        page_build_id => $page_build
    };

    # Log based on environment
    if ($self->CONF->is_production) {
        $self->_log_to_cloudwatch($log_entry);
    } else {
        $self->_log_to_devlog($log_entry);
    }

    return [
        $self->HTTP_OK,
        { success => 1 }
    ];
}

# A browser's policy report as an error report, or undef if an extension or a blank frame caused it. Addresses
# are logged without their query strings, which can carry sign-in links.
sub _from_policy_report {
    my ($self, $report) = @_;

    my %r;
    for my $field (qw(effective-directive violated-directive blocked-uri document-uri source-file script-sample line-number disposition)) {
        my $value = $report->{$field};
        $r{$field} = defined $value && !ref $value ? substr($value, 0, 300) : '';
    }
    s/[?#].*//s for @r{qw(blocked-uri document-uri source-file)};
    return if grep { /\A[a-z-]+-extension\b/i } @r{qw(blocked-uri source-file)};
    # A blank frame in the page, such as an ad's: it takes on the page's policy, but isn't ours
    return if $r{'document-uri'} =~ /\Aabout\b/i;

    my ($directive) = split(' ', $r{'effective-directive'} || $r{'violated-directive'});
    return {
        error_type => 'policy_violation',
        message => ($directive || 'unknown') . ': ' . ($r{'blocked-uri'} || 'unknown'),
        context => {
            url => $r{'document-uri'},
            source_file => $r{'source-file'},
            line => $r{'line-number'},
            sample => $r{'script-sample'},
            disposition => $r{disposition},
        },
    };
}

sub _is_rate_limited {
    my ($self, $ip) = @_;

    my $now = time();
    my $window_start = $now - $RATE_LIMIT_WINDOW;

    # Clean up old entries for this IP
    if (exists $rate_limit_cache{$ip}) {
        $rate_limit_cache{$ip} = [
            grep { $_ > $window_start } @{$rate_limit_cache{$ip}}
        ];
    } else {
        $rate_limit_cache{$ip} = [];
    }

    # Check if over limit
    if (scalar(@{$rate_limit_cache{$ip}}) >= $RATE_LIMIT_MAX) {
        return 1;  # Rate limited
    }

    # Record this request
    push @{$rate_limit_cache{$ip}}, $now;

    # Periodic cleanup of stale IPs (every ~100 requests, clean IPs with no recent activity)
    if (rand() < 0.01) {
        for my $cached_ip (keys %rate_limit_cache) {
            my @recent = grep { $_ > $window_start } @{$rate_limit_cache{$cached_ip}};
            if (@recent == 0) {
                delete $rate_limit_cache{$cached_ip};
            }
        }
    }

    return 0;  # Not rate limited
}

sub _log_to_devlog {
    my ($self, $log_entry) = @_;

    my $formatted = sprintf(
        "CLIENT ERROR [%s] user=%s ip=%s: %s | context=%s",
        $log_entry->{error_type},
        $log_entry->{username},
        $log_entry->{client_ip},
        $log_entry->{message},
        JSON::encode_json($log_entry->{context})
    );

    $self->devLog($formatted);

    return;
}

sub _log_to_cloudwatch {
    my ($self, $log_entry) = @_;

    try {
        # Suppress DIE handler for Paws calls - internal eval errors shouldn't trigger global handler
        local $SIG{__DIE__} = sub { };

        my $logs = Paws->service('CloudWatchLogs', region => $self->CONF->current_region);

        # Use date-based log stream name
        my ($sec, $min, $hour, $mday, $mon, $year) = gmtime();
        my $stream_name = sprintf("%s%04d-%02d-%02d",
            $LOG_STREAM_PREFIX, $year + 1900, $mon + 1, $mday);

        # Ensure log stream exists (create if not)
        try {
            $logs->CreateLogStream(
                LogGroupName => $LOG_GROUP_NAME,
                LogStreamName => $stream_name
            );
        } catch {
            # Stream already exists - that's fine
        };

        # Get sequence token for the stream
        my $streams = $logs->DescribeLogStreams(
            LogGroupName => $LOG_GROUP_NAME,
            LogStreamNamePrefix => $stream_name,
            Limit => 1
        );

        my $sequence_token;
        # Paws uses CamelCase accessors (LogStreams, UploadSequenceToken)
        if ($streams->LogStreams && @{$streams->LogStreams}) {
            $sequence_token = $streams->LogStreams->[0]->UploadSequenceToken;
        }

        # Put log event
        my $log_message = JSON::encode_json($log_entry);

        my %put_params = (
            LogGroupName => $LOG_GROUP_NAME,
            LogStreamName => $stream_name,
            LogEvents => [{
                Timestamp => $log_entry->{timestamp},
                Message => $log_message
            }]
        );

        # Include sequence token if we have one
        $put_params{SequenceToken} = $sequence_token if $sequence_token;

        $logs->PutLogEvents(%put_params);

    } catch {
        # Log failure to devLog as fallback
        $self->devLog("Failed to write client error to CloudWatch: $_");
        $self->_log_to_devlog($log_entry);
    };

    return;
}

# Allow guests to report errors (they're the ones most likely to have problems)


1;
