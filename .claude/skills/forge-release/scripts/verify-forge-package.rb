#!/usr/bin/env ruby
# frozen_string_literal: true

# Verifies that a built Puppet module package meets the Puppet Forge's
# packaging requirements before it is attached to a GitHub release or uploaded
# to the Forge.
#
# Usage:
#   ruby verify-forge-package.rb pkg/ghstwhl-munin-1.0.0.tar.gz \
#     --name ghstwhl-munin --version 1.0.0
#
# Exit status: 0 when no errors were found (warnings are allowed), 1 otherwise.

require 'json'
require 'optparse'
require 'rubygems/package'
require 'zlib'

MAX_PACKAGE_BYTES = 10 * 1024 * 1024 # Forge limit: 10 MB
REQUIRED_METADATA_FIELDS = %w[name version author license summary source dependencies].freeze
PROHIBITED_PATH_SEGMENTS = %w[.git .github .devcontainer .bundle .claude vendor pkg node_modules].freeze
COMMON_SPDX_LICENSES = %w[
  Apache-2.0 MIT BSD-2-Clause BSD-3-Clause ISC MPL-2.0
  GPL-2.0-only GPL-3.0-only LGPL-2.1-only LGPL-3.0-only AGPL-3.0-only
].freeze

def utf8?(data)
  data.to_s.dup.force_encoding(Encoding::UTF_8).valid_encoding?
end

options = {}
parser = OptionParser.new do |opts|
  opts.banner = "Usage: #{File.basename($PROGRAM_NAME)} TARBALL [--name NAME] [--version VERSION]"
  opts.on('--name NAME', 'Expected Forge module name, e.g. ghstwhl-munin') { |value| options[:name] = value }
  opts.on('--version VERSION', 'Expected module version, e.g. 1.0.0') { |value| options[:version] = value }
  opts.on('-h', '--help', 'Show this help') do
    puts opts
    exit 0
  end
end

begin
  parser.parse!
rescue OptionParser::ParseError => e
  abort "ERROR: #{e.message}\n#{parser.banner}"
end

tarball = ARGV.shift
abort "ERROR: missing module package path\n#{parser.banner}" unless tarball
abort "ERROR: #{tarball} does not exist" unless File.file?(tarball)

errors = []
warnings = []
notes = []

filename = File.basename(tarball)
filename_match = filename.match(
  /\A(?<name>[A-Za-z0-9][A-Za-z0-9_-]*)-(?<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)\.tar\.gz\z/
)
if filename_match
  filename_name = filename_match[:name]
  filename_version = filename_match[:version]
else
  errors << "filename must be <name>-<version>.tar.gz, got #{filename.inspect}"
  filename_name = nil
  filename_version = nil
end

expected_name = options[:name] || filename_name
expected_version = options[:version] || filename_version

if options[:name] && filename_name && options[:name] != filename_name
  errors << "filename prefix #{filename_name.inspect} does not match --name #{options[:name].inspect}"
end
if options[:version] && filename_version && options[:version] != filename_version
  errors << "filename version #{filename_version.inspect} does not match --version #{options[:version].inspect}"
end

package_size = File.size(tarball)
if package_size > MAX_PACKAGE_BYTES
  errors << "package is #{package_size} bytes; the Forge limit is 10,485,760 bytes (10 MB)"
end

entries = []
symlinks = []
metadata_raw = nil
metadata_entry = nil
docs = {}

begin
  Zlib::GzipReader.open(tarball) do |gzip|
    Gem::Package::TarReader.new(gzip) do |tar|
      tar.each do |entry|
        name = entry.full_name.sub(%r{/+\z}, '')
        next if name.empty?

        if entry.symlink?
          symlinks << name
          entries << name
        elsif entry.directory?
          entries << "#{name}/"
        elsif entry.file?
          entries << name
          next unless name.count('/') == 1 # only top-level files are of interest

          basename = File.basename(name)
          if basename == 'metadata.json'
            metadata_entry = name
            metadata_raw = entry.read
          elsif basename.match?(/\A(?:README|CHANGELOG|CHANGES|LICENSE|COPYING)/i)
            docs[basename] = entry.read
          end
        end
      end
    end
  end
rescue Zlib::GzipFile::Error, Gem::Package::TarInvalidError => e
  errors << "package is not a readable .tar.gz archive: #{e.message}"
end

unless symlinks.empty?
  errors << "package contains symlink(s), which the Forge does not support: #{symlinks.join(', ')}"
end

entries.each do |name|
  segments = name.split('/')
  prohibited = segments.find { |segment| PROHIBITED_PATH_SEGMENTS.include?(segment) }
  errors << "package contains a path that must not ship: #{name}" if prohibited

  if segments.first == 'spec' || segments.first == 'test'
    warnings << "package contains test content: #{name}"
  elsif segments.first == 'docs'
    warnings << "package contains internal docs: #{name}"
  elsif segments.length == 1 && segments.first.match?(/\A(?:Gemfile|Gemfile\.lock|Rakefile|\.fixtures\.yml|\.pdkignore|\.pmtignore|\.rubocop\.yml|BRANCH_PROTECTION\.md|CLAUDE\.md|CONTRIBUTING\.md|pdk\.yaml|provision\.yaml)\z/)
    warnings << "package contains development file: #{name}"
  end
end

top_levels = entries.map { |name| name.split('/').first }.uniq
expected_top_level = expected_name && expected_version ? "#{expected_name}-#{expected_version}" : nil

if top_levels.length != 1
  errors << "package must contain exactly one top-level directory, found #{top_levels.inspect}"
else
  top_level = top_levels.first
  if expected_top_level && top_level != expected_top_level
    errors << "top-level directory #{top_level.inspect} does not match #{expected_top_level.inspect}"
  end
  entries.each do |name|
    errors << "entry outside top-level directory: #{name}" unless name.split('/').first == top_level
  end
end

metadata = nil
if metadata_raw.nil?
  errors << 'package does not contain metadata.json at the top level'
elsif !utf8?(metadata_raw)
  errors << 'metadata.json is not valid UTF-8'
else
  begin
    metadata = JSON.parse(metadata_raw)
  rescue JSON::ParserError => e
    errors << "metadata.json is not valid JSON: #{e.message}"
  end

  if metadata && !metadata.is_a?(Hash)
    errors << 'metadata.json must contain a JSON object'
    metadata = nil
  end
end

if metadata
  REQUIRED_METADATA_FIELDS.each do |field|
    value = metadata[field]
    # An empty dependency list is valid Forge metadata.
    missing = value.nil? || (value.is_a?(String) && value.strip.empty?)
    errors << "metadata.json is missing required field #{field.inspect}" if missing
  end

  %w[author summary source].each do |field|
    value = metadata[field]
    next if value.nil? # Reported by the required-field check above.

    unless value.is_a?(String) && !value.strip.empty?
      errors << "metadata #{field} must be a non-empty string"
    end
  end

  name = metadata['name']
  if name.is_a?(String)
    unless name.match?(/\A[a-z0-9][a-z0-9_-]*-[a-z0-9][a-z0-9_-]*\z/)
      errors << "metadata name must be lowercase <forge-username>-<module>, got #{name.inspect}"
    end
    if expected_name && name != expected_name
      errors << "metadata name #{name.inspect} does not match expected name #{expected_name.inspect}"
    end
    forge_user = name.split('-', 2).first
    notes << "metadata name prefix implies the Forge publisher account must be #{forge_user.inspect}"
  end

  version = metadata['version']
  if version.is_a?(String)
    unless version.match?(/\A\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?\z/)
      errors << "metadata version must be semantic versioning (x.y.z), got #{version.inspect}"
    end
    if expected_version && version != expected_version
      errors << "metadata version #{version.inspect} does not match expected version #{expected_version.inspect}"
    end
    warnings << 'version has build metadata (+...); the Forge may reject or normalize it' if version.include?('+')
  end

  license = metadata['license']
  if license.is_a?(String) && !license.strip.empty?
    unless license.match?(/\A[A-Za-z0-9][A-Za-z0-9.+\- ()]*\z/)
      errors << "metadata license #{license.inspect} does not look like an SPDX identifier or expression"
    end
    unless COMMON_SPDX_LICENSES.include?(license)
      warnings << "license #{license.inspect} is not one of the common SPDX identifiers checked here; confirm it is a valid SPDX identifier"
    end
  elsif metadata.key?('license')
    errors << 'metadata license must be a non-empty string'
  end

  dependencies = metadata['dependencies']
  if dependencies.nil?
    # Already reported by the required-field check.
  elsif !dependencies.is_a?(Array)
    errors << 'metadata dependencies must be an array (use [] when there are none)'
  else
    dependency_names = []
    dependencies.each_with_index do |dependency, index|
      unless dependency.is_a?(Hash)
        errors << "dependencies[#{index}] must be an object"
        next
      end

      dependency_name = dependency['name']
      requirement = dependency['version_requirement']
      unless dependency_name.is_a?(String) && !dependency_name.empty? &&
             requirement.is_a?(String) && !requirement.empty?
        errors << "dependencies[#{index}] must have non-empty name and version_requirement"
      end

      if dependency_name.is_a?(String)
        dependency_names << dependency_name
        unless dependency_name.match?(%r{\A[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\z})
          errors << "dependencies[#{index}] name must use namespace/module form, got #{dependency_name.inspect}"
        end
        if dependency_name == 'puppetlabs/firewall'
          errors << 'puppetlabs/firewall must not be a runtime dependency (it is an optional integration only)'
        end
      end
    end

    unless dependency_names.include?('puppetlabs/stdlib')
      errors << 'metadata dependencies must include puppetlabs/stdlib (the module\'s only runtime dependency)'
    end
  end

  requirements = metadata['requirements']
  if requirements.nil?
    warnings << 'metadata requirements is missing; the Forge will infer the Puppet version range'
  elsif !requirements.is_a?(Array)
    errors << 'metadata requirements must be an array'
  else
    puppet_requirement = requirements.find { |item| item.is_a?(Hash) && item['name'] == 'puppet' }
    if puppet_requirement
      range = puppet_requirement['version_requirement'].to_s
      errors << 'puppet version_requirement needs a lower bound (>=)' unless range.match?(/>=\s*\d/)
      warnings << 'puppet version_requirement has no upper bound; the Forge will add one, but explicit bounds are clearer' unless range.match?(/<\s*\d/)
    else
      warnings << 'metadata requirements does not declare a puppet entry; the Forge will infer the Puppet version range'
    end

    requirements.each do |item|
      next unless item.is_a?(Hash) && item['name']
      warnings << "the Forge only uses requirements named 'puppet'; ignoring #{item['name'].inspect}" if item['name'] != 'puppet'
    end
  end

  tags = metadata['tags']
  if tags
    if !tags.is_a?(Array) || !tags.all? { |tag| tag.is_a?(String) }
      errors << 'metadata tags must be an array of strings'
    else
      errors << 'metadata tags must not contain whitespace' if tags.any? { |tag| tag.match?(/\s/) }
      warnings << "the Forge recommends 4-6 tags; found #{tags.length}" unless (4..6).cover?(tags.length)
    end
  end

  os_support = metadata['operatingsystem_support']
  if os_support && !(os_support.is_a?(Array) && os_support.all? { |item| item.is_a?(Hash) && item['operatingsystem'].is_a?(String) })
    errors << 'metadata operatingsystem_support must be an array of objects with an operatingsystem string'
  end

  %w[project_page issues_url].each do |field|
    warnings << "metadata #{field} is missing; it is optional but recommended for a Forge module" if metadata[field].to_s.strip.empty?
  end
end

docs.each do |basename, content|
  warnings << "#{basename} is not valid UTF-8; the Forge requires UTF-8 for rendered documentation" unless utf8?(content)
end

unless docs.keys.any? { |basename| basename.match?(/\AREADME/i) }
  warnings << 'package has no README; the Forge module page will not render one'
end
unless docs.keys.any? { |basename| basename.match?(/\ACHANGELOG/i) || basename.match?(/\ACHANGES/i) }
  warnings << 'package has no CHANGELOG; the Forge module page will not render one'
end
unless docs.keys.any? { |basename| basename.match?(/\ALICENSE/i) || basename.match?(/\ACOPYING/i) }
  warnings << 'package has no LICENSE/COPYING file; the Forge module page will not render one'
end

puts "Forge package: #{tarball}"
puts "  name:    #{metadata && metadata['name'] || expected_name || 'unknown'}"
puts "  version: #{metadata && metadata['version'] || expected_version || 'unknown'}"
puts "  size:    #{format('%.1f KiB', package_size / 1024.0)} (#{package_size} bytes)"
puts "  files:   #{entries.count { |name| !name.end_with?('/') }}"
puts

notes.each { |note| puts "NOTE:    #{note}" }
warnings.each { |warning| puts "WARNING: #{warning}" }
errors.each { |error| puts "ERROR:   #{error}" }
puts

if errors.empty?
  puts 'OK: package meets the checked Puppet Forge packaging requirements.'
  exit 0
else
  puts "FAILED: #{errors.length} error(s). Fix these before attaching or uploading the package."
  exit 1
end
