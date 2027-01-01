#!/usr/bin/env ruby
#
# hydration-refresh.rb: brings hydration/hydration_cache.json (the core nodes every web worker has in memory
# from its start, #4423) up to date with production. Runs jobs/job_hydration_cache.pl there, and downloads
# what it made. Commit the result; it goes live with the next deploy.

require 'aws-sdk-ec2'
require 'aws-sdk-s3'
require 'aws-sdk-ecs'
require 'fileutils'

@s3client = Aws::S3::Client.new(region: 'us-west-2')
@ecsclient = Aws::ECS::Client.new(region: 'us-west-2')
@ec2client = Aws::EC2::Client.new(region: 'us-west-2')

e2_cluster = "E2-App-ECS-Cluster"
subnet_placement=nil
security_group=nil
cluster=nil

@ec2client.describe_subnets.subnets.each do |subnet|
  subnet.tags.each do |tag|
    if tag.key.eql? 'aws:cloudformation:logical-id' and tag.value.eql? 'AppVPCSubnet1'
      subnet_placement = subnet.subnet_id
    end
  end
end

@ec2client.describe_security_groups.security_groups.each do |sg|
  if sg.group_name.eql? "E2-App-Webhead-Security-Group"
    security_group = sg.group_id
  end
end

if subnet_placement.nil?
  puts "Couldn't find subnet for placement of cron task"
  exit
end

if security_group.nil?
  puts "Couldn't find security group for placement of task"
  exit
end

@bucket = 'nodepack.everything2.com'
@key = 'hydration/hydration_cache.json'
target = File.expand_path("../#{@key}", __dir__)

# So that a job that fails leaves nothing to download
@s3client.delete_object(bucket: @bucket, key: @key)

puts "Making the bundle from the production database"
ecsresult = @ecsclient.run_task(cluster: e2_cluster, task_definition: "e2cron-family", overrides: {container_overrides: [{name: "e2app", command: ["/usr/bin/perl","/var/everything/jobs/job_hydration_cache.pl"]}]}, network_configuration: {awsvpc_configuration: {subnets: [subnet_placement], security_groups: [security_group], assign_public_ip: "ENABLED"}}, capacity_provider_strategy: [{capacity_provider: "FARGATE", weight: 1}])
task_arn = ecsresult.tasks[0].task_arn
puts "Watching task_arn: #{task_arn}"

done = nil
retries = 0
while(done.nil?)
  begin
    sleep 2
    current_status = @ecsclient.describe_tasks(cluster: e2_cluster, tasks: [task_arn]).tasks[0].last_status
    puts "Current hydration job status: #{current_status}"
    if current_status.eql? "STOPPED"
      done = 1
    end
  rescue SocketError => e
    if retries.eql? 6
      puts "Failing to monitor hydration job"
    else
      puts "Retrying connection: #{e.message}"
      retries = retries + 1
    end
  end
end

puts "Downloading #{@key} -> #{target}"
FileUtils.mkdir_p(File.dirname(target))
@s3client.get_object(bucket: @bucket, key: @key, response_target: target)
puts "Done"
