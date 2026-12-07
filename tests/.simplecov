# .simplecov - code coverage configuration for argivo

# Project name displayed in the coverage report
SimpleCov.project_name 'Argivo'

# Root directory of the installed Argivo files
SimpleCov.root '/usr/local'

# Coverage report directory
SimpleCov.coverage_dir ENV.fetch(
  'ARGIVO_COVERAGE_ROOT',
  File.expand_path('../coverage', __dir__)
)

# Only include the Argivo interpreter and its libraries
SimpleCov.add_filter do |file|
  file.filename != '/usr/local/bin/argivo' &&
    !file.filename.start_with?('/usr/local/lib/argivo/')
end

# Group source files
SimpleCov.add_group 'Interpreter', '/bin/argivo'
SimpleCov.add_group 'Public API', '/lib/argivo/public/'
SimpleCov.add_group 'Internal Libraries', '/lib/argivo/private/'

# Enable merging coverage results from previous executions
SimpleCov.use_merging true

# Configure the HTML report
SimpleCov.formatter = SimpleCov::Formatter::HTMLFormatter