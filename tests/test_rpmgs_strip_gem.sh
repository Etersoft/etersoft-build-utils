#!/bin/bash
# strip_vendored_binaries repacks ruby gems without the prebuilt binaries in them
set -eu

topdir=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM

fatal() { echo "$*" >&2; exit 1; }
info() { echo "$*" >&2; }
eval "$(sed -n '/^strip_vendored_binaries()/,/^}/p' "$topdir/bin/rpmgs")"

cd "$tmpdir"
mkdir -p vendor/cache data
printf 'module Foo; end\n' > data/foo.rb
printf '\177ELF\002\001\001\000binary' > data/foo.so
printf 'PK\003\004jar' > data/foo.jar
make_gem()
{
	tar -czf data.tar.gz -C data foo.rb foo.so foo.jar
	printf -- '--- !ruby/object:Gem::Specification\nname: %s\n' "$1" | gzip > metadata.gz
	printf -- '---\nSHA256:\n  metadata.gz: x\n  data.tar.gz: x\n' | gzip > checksums.yaml.gz
	tar -cf "vendor/cache/$1-1.0.gem" metadata.gz data.tar.gz checksums.yaml.gz
	rm -f data.tar.gz metadata.gz checksums.yaml.gz
}
make_gem foo
make_gem bar
printf 'vendor/cache/bar-*.gem/foo.jar\n' > keep

strip_vendored_binaries keep vendor
[ "$STRIPPED_BINARIES" = "3" ]
[ "$(tar -xOf vendor/cache/foo-1.0.gem data.tar.gz | tar -tzf - | sort | xargs echo)" = "foo.rb" ]
[ "$(tar -xOf vendor/cache/bar-1.0.gem data.tar.gz | tar -tzf - | sort | xargs echo)" = "foo.jar foo.rb" ]
# checksums are regenerated for the new data.tar.gz
sum="$(tar -xOf vendor/cache/foo-1.0.gem data.tar.gz | sha256sum | cut -d' ' -f1)"
tar -xOf vendor/cache/foo-1.0.gem checksums.yaml.gz | zcat | grep -qx "  data.tar.gz: $sum"

# the second run finds nothing to strip and keeps the gems as is
cp vendor/cache/foo-1.0.gem foo.gem
strip_vendored_binaries keep vendor
[ "$STRIPPED_BINARIES" = "0" ]
cmp -s foo.gem vendor/cache/foo-1.0.gem

echo "test_rpmgs_strip_gem: OK"
