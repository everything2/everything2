#!/usr/bin/env ruby

require 'aws-sdk-s3'
require 'getoptlong'
require 'open3'
require 'tmpdir'
require_relative 'stale_releases'

# Unbuffered, so CodeBuild log timestamps reflect when each line actually happened.
$stdout.sync = true

# S3 requests are the slow part of this script and they're independent, so run them on a
# fixed pool of threads (#4602). The AWS SDK client is thread-safe. The first exception in
# any worker is re-raised once all workers finish, which fails the build.
UPLOAD_THREADS = 16

def in_parallel(items, threads: UPLOAD_THREADS)
  queue = Queue.new
  items.each { |item| queue << item }
  errors = Queue.new
  workers = Array.new([threads, items.size].min) do
    Thread.new do
      loop do
        item = begin
          queue.pop(true)
        rescue ThreadError
          break
        end
        begin
          yield item
        rescue StandardError => e
          errors << e
        end
      end
    end
  end
  workers.each(&:join)
  raise errors.pop unless errors.empty?
end

def log(line)
  $stdout.write("#{line}\n")
end

def now
  Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

def elapsed(since)
  format('%.1fs', now - since)
end

PIPELINE_START = now

opts = GetoptLong.new(
  [ '--assets', GetoptLong::REQUIRED_ARGUMENT],
  [ '--region', GetoptLong::REQUIRED_ARGUMENT],
  [ '--testonly', GetoptLong::NO_ARGUMENT],
  [ '--ignore-warnings', GetoptLong::NO_ARGUMENT]
)

asset_bucket = 'deployed.everything2.com'
region = 'us-west-2'
testonly = nil
ignore_warnings = nil

opts.each do |opt, arg|
  case opt
    when '--assets'
      asset_bucket = arg
    when '--region'
      region = arg
    when '--testonly'
      testonly = 1
    when '--ignore-warnings'
      ignore_warnings = 1
  end
end

# Adaptive retries back off and rate-limit client-side when S3 answers SlowDown.
s3client = Aws::S3::Client.new(region: region, retry_mode: 'adaptive', max_attempts: 10)

puts "Using asset bucket: #{asset_bucket}"

everydir = File.expand_path(__dir__ + "/..")

assets = {'js' => {}, 'css' => {}, 'react' => {}}
static_assets = {}  # Separate hash for static assets (no minification/compression)

# MIME type mapping for static assets
STATIC_MIME_TYPES = {
  '.ttf' => 'font/ttf',
  '.woff' => 'font/woff',
  '.woff2' => 'font/woff2',
  '.eot' => 'application/vnd.ms-fontobject',
  '.otf' => 'font/otf',
  '.png' => 'image/png',
  '.gif' => 'image/gif',
  '.jpg' => 'image/jpeg',
  '.jpeg' => 'image/jpeg',
  '.svg' => 'image/svg+xml',
  '.ico' => 'image/x-icon',
  '.webp' => 'image/webp',
  '.css' => 'text/css',
  '.js' => 'application/javascript',
  '.json' => 'application/json',
  '.txt' => 'text/plain',
  '.html' => 'text/html',
  '.htm' => 'text/html',
  '.xml' => 'application/xml',
  '.swf' => 'application/x-shockwave-flash'
}.freeze

compress_start = now
['js','css','react'].each do |asset_type|
  Dir["#{everydir}/www/#{asset_type}/**/**"].each do |f|
    puts "Evaluating #{f}"
    next if File.directory?(f)
    basefile = f.gsub(/^#{everydir}\/www\/#{asset_type}\//,"")

    assets[asset_type][basefile] = {}

    if(asset_type.eql? 'js')
      out, err, status = Open3.capture3("npx terser #{f}")
      if(!err.eql? '' and ignore_warnings.nil?)
        puts "Got terser problem: #{err}"
        exit 1
      else
        assets[asset_type][basefile]['min'] = out
      end
    elsif(asset_type.eql? 'css')
      out, err, status = Open3.capture3("npx clean-css-cli #{f}")
      if(!err.eql? '' and ignore_warnings.nil?)
        puts "Got clean-css-cli problem: #{err}"
        exit 1
      else
        assets[asset_type][basefile]['min'] = out
      end
    elsif(asset_type.eql? 'react')
      assets[asset_type][basefile]['min'] = File.open(f).read
    end

    puts "Minified #{basefile}"
  end
end

# Compress every minified asset in one Node process (tools/compress_assets.mjs): gzip and
# Brotli quality 11, each verified to round-trip. Node's zlib has both built in, so the build host doesn't compile native Ruby gems for them (#4623).
COMPRESSED_ENCODINGS = %w[gzip br].freeze
Dir.mktmpdir('e2-assets') do |tmp|
  index = []
  assets.each_value do |files|
    files.each_value do |encoded|
      name = "a#{index.size}"
      File.binwrite(File.join(tmp, "#{name}.min"), encoded['min'])
      index << [name, encoded]
    end
  end
  out, status = Open3.capture2e('node', File.join(everydir, 'tools', 'compress_assets.mjs'), tmp)
  puts out
  abort "Asset compression failed (exit #{status.exitstatus})" unless status.success?
  index.each do |name, encoded|
    COMPRESSED_ENCODINGS.each do |encoding|
      file = File.join(tmp, "#{name}.#{encoding}")
      abort "Asset compression produced no #{encoding} copy for an asset" unless File.exist?(file)
      encoded[encoding] = File.binread(file)
    end
  end
end

# Process static assets (fonts, images) - no minification or compression
# These are binary files that are already optimized
Dir["#{everydir}/www/static/**/*"].each do |f|
  next if File.directory?(f)
  basefile = f.gsub(/^#{everydir}\/www\/static\//, "")

  # Read file content as binary
  content = File.binread(f)
  ext = File.extname(f).downcase
  content_type = STATIC_MIME_TYPES[ext] || 'application/octet-stream'

  static_assets[basefile] = {
    'content' => content,
    'content_type' => content_type
  }

  puts "Static asset: #{basefile} (#{content_type}, #{content.bytesize} bytes)"
end

puts "Found #{static_assets.size} static assets"
puts "Minified and compressed in #{elapsed(compress_start)}"

git_history = []

(0..8).to_a.each do |num|
  git_history.push `git -C #{everydir} log -n 1 --skip #{num} --pretty=format:"%H"`
  puts "Preserving commit: "+git_history[-1]
end

current_rev = git_history[0]

puts "Uploading to: #{current_rev}"

# Encoded copies, and the key prefix each is stored under. These are the ones
# Application::best_compression_type picks from (#4602, #4624).
ENCODING_PATHS = { 'min' => nil, 'gzip' => 'gzip', 'br' => 'br' }

uploads = []

assets.each_value do |files|
  files.each do |filename, encoded|
    content_type = "application/javascript"
    content_type = "text/css" if filename.match(/\.css$/)
    content_type = "image/x-icon" if filename.match(/\.ico$/)

    ENCODING_PATHS.each do |upload_type, encoding|
      args = {
        key: "#{current_rev}/#{encoding ? "#{encoding}/" : ''}#{filename}",
        content_type: content_type,
        body: encoded[upload_type],
      }
      args[:content_encoding] = encoding if encoding
      uploads << args
    end
  end
end

# Static assets (fonts, images) go to [commit]/static/[path] with no compression variants.
static_assets.each do |filename, data|
  uploads << { key: "#{current_rev}/static/#{filename}", content_type: data['content_type'], body: data['content'] }
end

if testonly.nil?
  puts "Uploading #{uploads.size} files with #{UPLOAD_THREADS} threads..."
  upload_start = now
  in_parallel(uploads) do |args|
    result = s3client.put_object(args.merge(bucket: asset_bucket, cache_control: "max-age=31536000"))
    raise "File upload failed: #{args[:key]}" if result.etag.nil?
    log "Uploaded: #{args[:key]}"
  end
  puts "Upload complete (#{uploads.size} files, #{static_assets.size} static) in #{elapsed(upload_start)}"
else
  uploads.each { |args| puts "Test only: would upload #{args[:key]} (#{args[:content_type]})" }
end

# Expire assets uploaded more than 30 days ago, except the last 9 commits' (stale_releases.rb).
# Each commit's assets live under a "<sha>/" prefix, so list the top-level prefixes first (one
# cheap call), ask when each was uploaded, then delete the stale ones a batch at a time.
# Expiry is housekeeping: a failure or a slow bucket must
# never fail the deploy, so errors are warnings and the work stops after a time budget.
# Whatever is left is expired by a later build.
EXPIRE_SECONDS = 60

if testonly.nil?
  expire_start = now
  keep = git_history.map { |rev| "#{rev}/" }
  expired = 0

  begin
    prefixes = []
    stray_keys = []
    s3client.list_objects_v2(bucket: asset_bucket, delimiter: '/').each do |page|
      prefixes.concat(page.common_prefixes.map(&:prefix))
      stray_keys.concat(page.contents.map(&:key))
    end
    uploaded_at = {}
    lock = Mutex.new
    in_parallel(prefixes - keep) do |prefix|
      first = s3client.list_objects_v2(bucket: asset_bucket, prefix: prefix, max_keys: 1).contents.first
      lock.synchronize { uploaded_at[prefix] = first&.last_modified }
    end
    stale = stale_releases(uploaded_at, keep: keep)
    puts "Found #{prefixes.size} commit prefixes; #{stale.size} were uploaded more than #{KEEP_RELEASE_DAYS} days ago"

    delete_keys = lambda do |keys|
      result = s3client.delete_objects(bucket: asset_bucket, delete: { objects: keys.map { |key| { key: key } }, quiet: true })
      result.errors.first(5).each { |err| puts "Warning: could not expire #{err.key}: #{err.code}" }
      expired += keys.size - result.errors.size
    end

    delete_keys.call(stray_keys) unless stray_keys.empty?

    stale.each do |prefix|
      if now - expire_start > EXPIRE_SECONDS
        puts "Expiry time budget (#{EXPIRE_SECONDS}s) reached; remaining old assets will be expired on a later build"
        break
      end
      s3client.list_objects_v2(bucket: asset_bucket, prefix: prefix).each do |page|
        keys = page.contents.map(&:key)
        delete_keys.call(keys) unless keys.empty?
      end
      log "Expired #{prefix}"
    end
  rescue Aws::Errors::ServiceError, Seahorse::Client::NetworkingError => e
    puts "Warning: asset expiry stopped early (#{e.class}: #{e.message}); remaining old assets will be expired on a later build"
  end

  puts "Expired #{expired} old assets in #{elapsed(expire_start)}"
else
  puts "Test only, not expiring old assets"
end

puts "Asset pipeline finished in #{elapsed(PIPELINE_START)}"
