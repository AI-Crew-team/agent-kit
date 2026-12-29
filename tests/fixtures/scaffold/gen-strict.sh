#!/bin/sh
# Fixture generator that refuses a folder with anything in it, as `ng new` and `flutter create` do in some forms.
if [ -n "$(ls -A .)" ]; then echo "generator: this folder is not empty" >&2; exit 1; fi
exec sh "$(dirname "$0")/gen.sh"
