#!/bin/bash
# Mounted over /usr/bin/find inside a test image. Records each launch, then runs the real find
# under the name the wrapper gives it. (A script cannot see its own argv[0].)
printf '%s\0' "$#" "$@" >>/tmp/launches
exec -a find /opt/find.real "$@"
