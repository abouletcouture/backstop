#!/usr/bin/env bash
set -u

# -------- Config --------
BUCKET="powergo-motor-media"
REGION="ca-central-1"
PREFIX="public/temp/backstop"

S3_REF="s3://${BUCKET}/${PREFIX}/reference"
RUN_ID="$(date +"%Y-%m-%d_%H%M%S")"
S3_RUN="s3://${BUCKET}/${PREFIX}/runs/${RUN_ID}"

LOCAL_REF="backstop_data/bitmaps_reference"
LOCAL_TEST="backstop_data/bitmaps_test"
LOCAL_REPORT="backstop_data/html_report"

# -------- Flags --------
UPDATE_REFERENCE=false
if [[ "${1:-}" == "--update-reference" ]]; then
  UPDATE_REFERENCE=true
fi

echo "=== Visual Regression Run: ${RUN_ID} ==="
echo "S3 baseline: ${S3_REF}"
echo "S3 run:      ${S3_RUN}"
echo

# -------- Optional: update baseline from referenceUrl --------
if [ "$UPDATE_REFERENCE" = true ]; then
  echo "⚠️  --update-reference enabled"
  echo "1) Regenerating baseline locally from referenceUrl (backstop reference)..."
  npx backstop reference

  echo
  echo "2) Uploading updated baseline to S3 (reference/)..."
  aws s3 sync "${LOCAL_REF}/" "${S3_REF}/" --delete
  echo
else
  echo "1) Using existing baseline from S3"
fi

# -------- Pull baseline (always, to ensure local matches S3) --------
echo "3) Pull baselines from S3 -> ${LOCAL_REF}"
rm -rf "${LOCAL_REF}"
mkdir -p "${LOCAL_REF}"
aws s3 sync "${S3_REF}/" "${LOCAL_REF}/"

# -------- Run test --------
echo
echo "4) Run backstop test"
set +e
npx backstop test
TEST_EXIT=$?
set -e

# -------- Upload artifacts (always) --------
echo
echo "5) Upload report + screenshots to S3"

# HTML report
if [ -d "${LOCAL_REPORT}" ]; then
  aws s3 sync "${LOCAL_REPORT}/" "${S3_RUN}/html_report/"
else
  echo "WARN: ${LOCAL_REPORT} not found"
fi

# Test screenshots
if [ -d "${LOCAL_TEST}" ]; then
  aws s3 sync "${LOCAL_TEST}/" "${S3_RUN}/bitmaps_test/"
else
  echo "WARN: ${LOCAL_TEST} not found"
fi

# Reference screenshots (needed so report can display baselines)
if [ -d "${LOCAL_REF}" ]; then
  aws s3 sync "${LOCAL_REF}/" "${S3_RUN}/bitmaps_reference/"
else
  echo "WARN: ${LOCAL_REF} not found"
fi

# -------- Output links --------
echo
echo "6) Links"
REPORT_PATH="${PREFIX}/runs/${RUN_ID}/html_report/index.html"
REPORT_HTTP="https://${BUCKET}.s3.${REGION}.amazonaws.com/${REPORT_PATH}"

echo "Report (HTTP): ${REPORT_HTTP}"
echo "Report (S3):   s3://${BUCKET}/${REPORT_PATH}"

echo
if [ $TEST_EXIT -ne 0 ]; then
  echo "Result: ❌ FAILED (diffs found). Exit code: ${TEST_EXIT}"
else
  echo "Result: ✅ PASSED."
fi

exit $TEST_EXIT
