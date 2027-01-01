#!/bin/bash
# Runs a command and ends it for good after some seconds, because xcodebuild doesn't always stop when asked.
#   with-limit.sh 600 test.log xcodebuild …
# Everything it says goes into the log.
limit=$1 log=$2
shift 2
"$@" > "$log" 2>&1 &
job=$!
(sleep "$limit"; kill -9 $job && echo "Ended after $limit seconds" >> "$log") > /dev/null 2>&1 &
guard=$!
wait $job
result=$?
kill $guard 2> /dev/null
exit $result
