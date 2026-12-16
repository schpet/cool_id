default:
    just -l -u

# Prepare the latest changelog version for review. GitHub Actions publishes the gem.
prepare-release:
    #!/usr/bin/env bash
    set -euo pipefail
    version=$(changelog version latest)
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid release version: $version" >&2; exit 1; }
    ruby -i -pe "sub(/VERSION = \".*\"/, 'VERSION = \"$version\"')" lib/cool_id/version.rb
    ruby -r ./lib/cool_id/version -e 'abort "Version update failed" unless CoolId::VERSION == ARGV.fetch(0)' "$version"
    bundle lock --local
    bundle exec rake build
    echo "After merging the version bump, publish a GitHub release tagged v$version."

ruby_sources := "lib spec Gemfile Rakefile cool_id.gemspec bin/console"

# Format Ruby files in place
fmt:
    mise exec -- rubyfmt --fail-fast --in-place {{ruby_sources}}

# Check Ruby formatting without changing files
fmt-check:
    mise exec -- rubyfmt --fail-fast --check {{ruby_sources}}
