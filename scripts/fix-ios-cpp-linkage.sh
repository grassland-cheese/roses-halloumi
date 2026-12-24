#!/bin/bash

# Fix duplicate C++ standard library linkage in CocoaPods
# This script patches the generated Podfile's post_install hook.
#
# The previous version deleted every line containing only "end" and
# truncated the file at "post_install", which corrupts the current
# Expo Podfile template (it has a top-level `def ccache_enabled?`
# and a `target ... do` block, both closed by a bare "end").
# Instead, insert the fix inside the existing post_install hook,
# or append a hook if the Podfile does not have one.

set -e

PODFILE_PATH="${1:-.}/Podfile"

if [ ! -f "$PODFILE_PATH" ]; then
  echo "Error: Podfile not found at $PODFILE_PATH"
  exit 1
fi

echo "Fixing C++ standard library linkage in Podfile..."

if grep -q "grassland-cpp-linkage-fix" "$PODFILE_PATH"; then
  echo "✓ Podfile already has C++ linkage fixes"
  exit 0
fi

# Backup original
cp "$PODFILE_PATH" "$PODFILE_PATH.bak"

# Ruby snippet inserted inside post_install (installer is in scope).
SNIPPET_FILE="$(mktemp)"
trap 'rm -f "$SNIPPET_FILE"' EXIT
cat > "$SNIPPET_FILE" << 'RUBY_EOF'
    # grassland-cpp-linkage-fix: consistent C++ standard library linkage
    installer.pods_project.targets.each do |target|
      target.build_configurations.each do |config|
        config.build_settings['CLANG_CXX_LIBRARY'] = 'libc++'
        if config.build_settings['OTHER_LDFLAGS']
          other_ldflags = config.build_settings['OTHER_LDFLAGS']
          if other_ldflags.is_a?(String)
            other_ldflags = other_ldflags.gsub(/-lc\+\+/, '').strip
            config.build_settings['OTHER_LDFLAGS'] = other_ldflags.empty? ? nil : other_ldflags
          elsif other_ldflags.is_a?(Array)
            other_ldflags = other_ldflags.reject { |flag| flag == '-lc++' }
            config.build_settings['OTHER_LDFLAGS'] = other_ldflags.empty? ? nil : other_ldflags
          end
        end
      end
    end
RUBY_EOF

if grep -Eq '^[[:space:]]*post_install[[:space:]]+do[[:space:]]*\|installer\|' "$PODFILE_PATH"; then
  # Insert snippet right after the existing post_install line, keeping
  # react_native_post_install and every block-closing "end" intact.
  awk -v snippet="$SNIPPET_FILE" '
    { print }
    !inserted && $0 ~ /^[[:space:]]*post_install[[:space:]]+do[[:space:]]*\|installer\|/ {
      while ((getline line < snippet) > 0) print line
      inserted = 1
    }
  ' "$PODFILE_PATH.bak" > "$PODFILE_PATH.new"
else
  # No existing hook: append one at the end of the Podfile.
  {
    cat "$PODFILE_PATH.bak"
    echo ""
    echo "post_install do |installer|"
    cat "$SNIPPET_FILE"
    echo "end"
  } > "$PODFILE_PATH.new"
fi

mv "$PODFILE_PATH.new" "$PODFILE_PATH"

echo "✓ Podfile updated with C++ linkage fixes"
